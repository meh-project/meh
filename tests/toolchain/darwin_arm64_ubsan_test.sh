#!/bin/sh
# Paired acceptance checks for direct Darwin/arm64 signed arithmetic UBSan.
set -eu

compiler=${1:?usage: darwin_arm64_ubsan_test.sh COMPILER STDLIB}
stdlib=${2:?usage: darwin_arm64_ubsan_test.sh COMPILER STDLIB}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
case "$(uname -s):$(uname -m)" in
	Darwin:arm64) ;;
	*) echo 'darwin_arm64_ubsan_test: omitted (requires Darwin/arm64)'; exit 0 ;;
esac

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
fixtures=$root/tests/toolchain/fixtures/darwin_arm64_ubsan
timeout=$(command -v gtimeout || command -v timeout || true)
[ -x "$compiler" ] && [ -d "$stdlib" ] && [ -n "$timeout" ] || {
	echo 'darwin_arm64_ubsan_test: compiler, stdlib and timeout are required' >&2
	exit 1
}

tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-darwin-ubsan.XXXXXX") || exit 1
trap 'rm -rf "$tmp"' EXIT
trap 'exit 1' HUP INT TERM

passed=0

expected_output() {
	case "$1" in
		safe_arithmetic) printf '42\n38\n80\n-21\n-9223372036854775808\n9223372036854775807\nminimum multiplication ok\n' ;;
		minimum_literal) printf '%s\n%s\n%s\n%s\n%s\nminimum literal ok\n' '-9223372036854775808' '-9223372036854775808' '-9223372036854775808' '-9223372036854775808' '-9223372036854775808' ;;
		narrow_compound) printf '%s\n' '-128' ;;
		unsigned_wrap) printf '0\n' ;;
		signed_wrap) printf '%s\n' '-9223372036854775808' ;;
		*) return 1 ;;
	esac
}

build() {
	backend=$1
	name=$2
	sanitizer=$3
	verbose=$4
	work=$tmp/$backend/$name
	source=$fixtures/$name/main.meh
	mkdir -p "$work"
	set --
	if [ "$sanitizer" = undefined ]; then set -- "$@" --sanitize=undefined; fi
	if [ "$verbose" = yes ]; then set -- "$@" --verbose; fi
	if ! MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/cache-$backend" \
		"$timeout" -k 5 90 "$compiler" build "$source" --stdlib "$stdlib" \
		--static-runtime --static-stdlib --force -o "$work/program" "$@" \
		> "$work/build.log" 2>&1; then
		cat "$work/build.log" >&2
		echo "darwin_arm64_ubsan_test: $backend/$name build failed or timed out" >&2
		return 1
	fi
	printf '%s\n' "$work/program"
}

check_success() {
	backend=$1
	name=$2
	sanitizer=$3
	verbose=$4
	program=$(build "$backend" "$name" "$sanitizer" "$verbose")
	work=$(dirname -- "$program")
	if ! expected_output "$name" > "$work/expected.stdout"; then
		echo "darwin_arm64_ubsan_test: no expected output for $name" >&2
		return 1
	fi
	set +e
	"$timeout" -k 2 10 "$program" > "$work/stdout" 2> "$work/stderr"
	rc=$?
	set -e
	if [ "$rc" -ne 0 ] || [ "$rc" -eq 124 ] || [ "$rc" -eq 137 ] ||
		! cmp -s "$work/expected.stdout" "$work/stdout" || [ -s "$work/stderr" ]; then
		cat "$work/stdout" "$work/stderr" >&2
		echo "darwin_arm64_ubsan_test: $backend/$name output differed (status $rc)" >&2
		return 1
	fi
	if [ "$backend" = darwin-arm64 ] && [ "$verbose" = yes ]; then
		if grep -E '(^|[ /])(llvm-mc|opt|llc)([[:space:]]|$)' "$work/build.log" >/dev/null; then
			cat "$work/build.log" >&2
			echo 'darwin_arm64_ubsan_test: verbose direct build invoked an LLVM code generator' >&2
			return 1
		fi
	fi
	passed=$((passed + 1))
	printf '%s/%s: pass\n' "$backend" "$name"
}

check_overflow() {
	backend=$1
	name=$2
	work=$tmp/$backend/$name
	source=$fixtures/$name/main.meh
	program=$(build "$backend" "$name" undefined no)
	line=$(awk '/overflow under test/ { print NR; exit }' "$source")
	[ -n "$line" ] || { echo "darwin_arm64_ubsan_test: missing marked expression in $source" >&2; return 1; }
	set +e
	"$timeout" -k 2 10 "$program" > "$work/stdout" 2> "$work/stderr"
	rc=$?
	set -e
	if [ "$rc" -ne 134 ] || [ -s "$work/stdout" ]; then
		cat "$work/stdout" "$work/stderr" >&2
		echo "darwin_arm64_ubsan_test: $backend/$name expected SIGABRT status 134, got $rc" >&2
		return 1
	fi
	printf 'runtime: signed integer arithmetic overflow at %s:%s\n' "$source" "$line" > "$work/expected.diagnostic"
	sed -n '1p' "$work/stderr" > "$work/diagnostic"
	if ! cmp -s "$work/expected.diagnostic" "$work/diagnostic" ||
		! grep -Fq 'runtime: backtrace:' "$work/stderr"; then
		cat "$work/stdout" "$work/stderr" >&2
		echo "darwin_arm64_ubsan_test: $backend/$name diagnostic was missing or unlabelled (status $rc)" >&2
		return 1
	fi
	passed=$((passed + 1))
	printf '%s/%s: overflow diagnosed (status %s)\n' "$backend" "$name" "$rc"
}

check_minimum_literal_ir() {
	work=$tmp/minimum-literal-ir
	source=$fixtures/minimum_literal/main.meh
	mkdir -p "$work"
	if ! MEH_CACHE_DIR="$tmp/minimum-literal-ir-cache" \
		"$timeout" -k 5 90 "$compiler" emit-ir "$source" --stdlib "$stdlib" \
		--force -o "$work/module.ll" > "$work/emit.log" 2>&1; then
		cat "$work/emit.log" >&2
		echo 'darwin_arm64_ubsan_test: minimum literal IR emission failed' >&2
		return 1
	fi
	for function in minimumLiteral groupedMinimumLiteral nestedGroupedMinimumLiteral; do
		awk -v target="@mehfn.$function(" '
			/^define/ && index($0, target) { active=1 }
			active { print }
			active && /^}/ { exit }
		' "$work/module.ll" > "$work/$function.ll"
		if ! grep -Fq 'ret i64 -9223372036854775808' "$work/$function.ll" ||
			grep -Fq 'sub nsw i64 0,' "$work/$function.ll"; then
			cat "$work/$function.ll" >&2
			echo "darwin_arm64_ubsan_test: $function was emitted as overflowing negation" >&2
			return 1
		fi
	done
	awk '
		/^define/ && index($0, "@mehfn.dynamicNegation(") { active=1 }
		active { print }
		active && /^}/ { exit }
	' \
		"$work/module.ll" > "$work/dynamicNegation.ll"
	grep -Fq 'sub nsw i64 0,' "$work/dynamicNegation.ll" || {
		cat "$work/dynamicNegation.ll" >&2
		echo 'darwin_arm64_ubsan_test: dynamic signed negation lost its overflow assumption' >&2
		return 1
	}
	printf 'LLVM IR check: direct and grouped minimum literals are constants; dynamic signed negation retains nsw\n'
}

for backend in llvm darwin-arm64; do
	check_success "$backend" safe_arithmetic undefined no
	# The previous row prepares the runtime; inspect this direct command warm.
	verbose=no
	if [ "$backend" = darwin-arm64 ]; then verbose=yes; fi
	check_success "$backend" minimum_literal undefined "$verbose"
	check_success "$backend" narrow_compound undefined no
	check_success "$backend" unsigned_wrap undefined no
	check_success "$backend" signed_wrap none no
	check_overflow "$backend" overflow_binary
	check_overflow "$backend" overflow_compound
	check_overflow "$backend" overflow_list_compound
done

check_minimum_literal_ir

echo "darwin_arm64_ubsan_test: $passed backend-fixture checks passed"

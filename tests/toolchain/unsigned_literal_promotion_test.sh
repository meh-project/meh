#!/bin/sh
# Paired regressions for non-negative signed literals promoted to unsigned.
set -eu

compiler=${1:?usage: unsigned_literal_promotion_test.sh COMPILER STDLIB}
stdlib=${2:?usage: unsigned_literal_promotion_test.sh COMPILER STDLIB}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
case "$(uname -s):$(uname -m)" in
	Darwin:arm64) ;;
	*) echo 'unsigned_literal_promotion_test: omitted (requires Darwin/arm64)'; exit 0 ;;
esac

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
fixtures=$root/tests/toolchain/fixtures/unsigned_literal_promotion
timeout=$(command -v gtimeout || command -v timeout || true)
[ -x "$compiler" ] && [ -d "$stdlib" ] && [ -n "$timeout" ] || {
	echo 'unsigned_literal_promotion_test: compiler, stdlib and timeout are required' >&2
	exit 1
}

tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-unsigned-promotion.XXXXXX") || exit 1
trap 'rm -rf "$tmp"' EXIT
trap 'exit 1' HUP INT TERM

expected_output() {
	case "$1" in
		arithmetic) printf '9223372036854775808\n9223372036854775808\n3\n3\n12\n12\n4\n4\n2\n2\n' ;;
		comparisons) printf 'true\ntrue\ntrue\ntrue\ntrue\n' ;;
		enums) printf '9223372036854775808\ntrue\n' ;;
		contexts) printf '9223372036854775808\n9223372036854775808\n9223372036854775808\n9223372036854775810\n9223372036854775808\n9223372036854775808\n9223372036854775808\n' ;;
		signed_min) printf '%s\n' '-9223372036854775808' ;;
		bitwise) printf '9223372036854775808\n1\n3\n' ;;
		*) return 1 ;;
	esac
}

check_fixture() {
	backend=$1
	mode=$2
	name=$3
	work=$tmp/$backend/$mode/$name
	source=$fixtures/$name/main.meh
	mkdir -p "$work"
	if [ "$mode" = undefined ]; then sanitizer=--sanitize=undefined; else sanitizer=; fi
	if ! MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/cache-$backend-$mode" \
		"$timeout" -k 5 90 "$compiler" build "$source" --stdlib "$stdlib" \
		--static-runtime --static-stdlib --force $sanitizer -o "$work/program" \
		> "$work/build.log" 2>&1; then
		cat "$work/build.log" >&2
		echo "unsigned_literal_promotion_test: $backend/$mode/$name build failed or timed out" >&2
		return 1
	fi
	if ! expected_output "$name" > "$work/expected.stdout"; then
		echo "unsigned_literal_promotion_test: no expected output for $name" >&2
		return 1
	fi
	set +e
	"$timeout" -k 2 10 "$work/program" > "$work/stdout" 2> "$work/stderr"
	rc=$?
	set -e
	if [ "$rc" -ne 0 ] || [ "$rc" -eq 124 ] || [ "$rc" -eq 137 ] ||
		! cmp -s "$work/expected.stdout" "$work/stdout" || [ -s "$work/stderr" ]; then
		cat "$work/stdout" "$work/stderr" >&2
		echo "unsigned_literal_promotion_test: $backend/$mode/$name differed (status $rc)" >&2
		return 1
	fi
	printf '%s/%s/%s: pass\n' "$backend" "$mode" "$name"
}

passed=0
for backend in llvm darwin-arm64; do
	for mode in plain undefined; do
		for name in arithmetic comparisons enums contexts signed_min bitwise; do
			check_fixture "$backend" "$mode" "$name"
			passed=$((passed + 1))
		done
	done
done

echo "unsigned_literal_promotion_test: $passed backend-mode-fixture checks passed"

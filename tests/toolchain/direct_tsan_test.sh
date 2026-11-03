#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${MEHC:-${1:-${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/build/standalone-v0/mehc}}
stdlib=${MEH_STDLIB:-${2:-$root/stdlib}}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
case "$(uname -s):$(uname -m)" in
	Darwin:arm64) ;;
	*) echo 'direct_tsan_test: omitted (requires Darwin/arm64)'; exit 0 ;;
esac

timeout=$(command -v gtimeout || command -v timeout || true)
symbolizer=${LLVM_SYMBOLIZER:-$(command -v llvm-symbolizer || true)}
objdump=${LLVM_OBJDUMP:-$(command -v llvm-objdump || true)}
if [ -z "$symbolizer" ] && [ -x /opt/homebrew/opt/llvm/bin/llvm-symbolizer ]; then
	symbolizer=/opt/homebrew/opt/llvm/bin/llvm-symbolizer
fi
if [ -z "$objdump" ] && [ -x /opt/homebrew/opt/llvm/bin/llvm-objdump ]; then
	objdump=/opt/homebrew/opt/llvm/bin/llvm-objdump
fi
[ -x "$compiler" ] && [ -d "$stdlib" ] && [ -n "$timeout" ] && [ -x "$symbolizer" ] && [ -x "$objdump" ] || {
	echo 'direct_tsan_test: compiler, stdlib, timeout, llvm-symbolizer and llvm-objdump are required' >&2
	exit 1
}

fixture_root=$root/tests/toolchain/fixtures/direct_tsan
list_fixture_root=$root/tests/toolchain/fixtures/tsan_runtime_exclusion
out=$(mktemp -d "${TMPDIR:-/tmp}/meh-direct-tsan.XXXXXX") || exit 1
cleanup()
{
	rc=$?
	trap - EXIT
	if [ "$rc" -eq 0 ]; then rm -rf "$out"; else echo "direct_tsan_test: artifacts preserved in $out" >&2; fi
	exit "$rc"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

fail()
{
	echo "direct_tsan_test: $*" >&2
	exit 1
}

stage_source()
{
	backend=$1 family=$2 kind=$3
	name=$backend-$family-$kind
	mkdir -p "$out/fixtures/$name"
	if [ "$family" = indexed_list ] || [ "$family" = foreach_list ]; then
		cp "$list_fixture_root/$family-$kind.meh" "$out/fixtures/$name/main.meh"
	else
		cp "$fixture_root/$family/$kind/main.meh" "$out/fixtures/$name/main.meh"
	fi
}

build_once()
{
	backend=$1 name=$2 source=$3 sanitizer=$4
	log=$5
	binary=$out/bin/$name
	set -- --workers=1 --debug-info --force --verbose
	if [ "$sanitizer" = yes ]; then set -- --sanitize=thread "$@"; fi
	mkdir -p "$out/bin"
	set +e
	MEH_BACKEND="${backend#darwin-arm64}" MEHPROCS=1 MEH_CACHE_DIR="$out/cache-$backend" \
		"$timeout" -k 10 120 "$compiler" build "$source" --stdlib "$stdlib" \
			--runtime full --static-runtime --static-stdlib "$@" -o "$binary" \
			>"$log" 2>&1
	rc=$?
	set -e
	[ "$rc" -eq 0 ] || {
		cat "$log" >&2
		fail "$name build failed with status $rc"
	}
	printf '%s\n' "$rc" >"$out/$name.build.status"
}

check_direct_pipeline()
{
	name=$1 log=$2
	if grep -E '(^|[ /])(llvm-mc|opt|llc)([[:space:]]|$)' "$log" >/dev/null; then
		cat "$log" >&2
		fail "$name direct build invoked an LLVM code generator"
	fi
}

build()
{
	backend=$1 name=$2 source=$3 sanitizer=$4
	build_once "$backend" "$name" "$source" "$sanitizer" "$out/$name.build.log"
	if [ "$backend" = darwin-arm64 ]; then
		build_once "$backend" "$name" "$source" "$sanitizer" "$out/$name.warm.build.log"
		check_direct_pipeline "$name" "$out/$name.warm.build.log"
	fi
}

run_safe()
{
	backend=$1 name=$2 family=$3
	set +e
	MEHPROCS=1 MEH_LEAK=1 TSAN_SYMBOLIZER_PATH="$symbolizer" \
		TSAN_OPTIONS="halt_on_error=1:abort_on_error=0:exitcode=66:external_symbolizer_path=$symbolizer" \
		"$timeout" -k 2 15 "$out/bin/$name" >"$out/$name.stdout" 2>"$out/$name.stderr"
	rc=$?
	set -e
	printf '%s\n' "$rc" >"$out/$name.status"
	[ "$rc" -eq 0 ] || {
		cat "$out/$name.stdout" "$out/$name.stderr" >&2
		fail "$name exited with status $rc"
	}
	case "$family" in
		raw_overlap) printf 'aligned raw overlap safe ok\n' >"$out/$name.expected.stdout" ;;
		runtime_alloc_boundaries) printf 'runtime allocation boundaries ok\n' >"$out/$name.expected.stdout" ;;
		compound_field_cancel) printf 'compound field cancellation ok\n' >"$out/$name.expected.stdout" ;;
		timed_join) printf 'timed join ok\n' >"$out/$name.expected.stdout" ;;
		*) : >"$out/$name.expected.stdout" ;;
	esac
	cmp -s "$out/$name.expected.stdout" "$out/$name.stdout" || fail "$name stdout differed"
	printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' >"$out/$name.expected.stderr"
	cmp -s "$out/$name.expected.stderr" "$out/$name.stderr" || {
		cat "$out/$name.stderr" >&2
		fail "$name stderr or leak report differed"
	}
}

check_accesses()
{
	backend=$1 name=$2 family=$3
	awk '
		/^[[:space:]]*(Previous )?([Aa]tomic )?([Rr]ead|[Ww]rite) of size [0-9]+ at 0x/ { access++; next }
		access == 1 && /main\.meh:[0-9]+/ { first = 1 }
		access == 2 && /main\.meh:[0-9]+/ { second = 1 }
		END { exit !(access >= 2 && first && second) }
	' "$out/$name.stderr" >/dev/null 2>&1 && source_lines=yes || source_lines=no
	grep -Ei '^[[:space:]]*(Previous )?([Aa]tomic )?(Read|Write) of size [0-9]+ at 0x' "$out/$name.stderr" |
		awk -v overlap_only="$([ "$family" = raw_overlap ] && echo yes || echo no)" '
			function hexnum(s,    i, n, c, d) {
				sub(/^0x/, "", s); n = 0
				for (i = 1; i <= length(s); i++) {
					c = tolower(substr(s, i, 1)); d = index("0123456789abcdef", c) - 1
					if (d < 0) return -1
					n = n * 16 + d
				}
				return n
			}
			/^[[:space:]]*(Previous )?([Aa]tomic )?([Rr]ead|[Ww]rite) of size [0-9]+ at 0x/ {
				if (++count > 2) next
				line = $0
				width = line; sub(/^.* of size /, "", width); sub(/ .*/, "", width)
				address = line; sub(/^.* at /, "", address); sub(/ .*/, "", address)
				size[count] = width + 0; addr[count] = hexnum(address)
				if (line ~ /[Rr]ead of size/) read_seen = 1
				if (line ~ /[Ww]rite of size/) write_seen = 1
			}
			END {
				if (count != 2 || !read_seen || !write_seen || addr[1] < 0 || addr[2] < 0) exit 1
				if (overlap_only == "yes") exit !(addr[1] < addr[2] + size[2] && addr[2] < addr[1] + size[1])
				exit !(addr[1] == addr[2])
			}
		' || fail "$name conflicting accesses do not overlap at the same location"
	if [ "$backend" = darwin-arm64 ]; then
		[ "$source_lines" = yes ] || fail "$name lacks source-labelled accesses in main.meh"
		return
	fi
	case "$family" in
		foreach_list) grep -Fq 'mehfn.scan' "$out/$name.stderr" && grep -Fq 'mehfn.update' "$out/$name.stderr" || fail "$name lacks scan/update attribution" ;;
		atomic) grep -Eq 'mehfn\.(plainWorker|atomicWorker|atomicStep)' "$out/$name.stderr" || fail "$name lacks atomic user attribution" ;;
		raw_overlap) grep -Fq 'mehfn.readShared' "$out/$name.stderr" && grep -Fq 'mehfn.writeShared' "$out/$name.stderr" || fail "$name lacks raw read/write attribution" ;;
		*) grep -Fq 'mehfn.access' "$out/$name.stderr" || fail "$name lacks mehfn.access attribution" ;;
	esac
}

run_race()
{
	backend=$1 name=$2 family=$3
	set +e
	MEHPROCS=1 TSAN_SYMBOLIZER_PATH="$symbolizer" \
		TSAN_OPTIONS="halt_on_error=1:abort_on_error=0:exitcode=66:external_symbolizer_path=$symbolizer" \
		"$timeout" -k 2 15 "$out/bin/$name" >"$out/$name.stdout" 2>"$out/$name.stderr"
	rc=$?
	set -e
	printf '%s\n' "$rc" >"$out/$name.status"
	[ "$rc" -eq 66 ] || {
		cat "$out/$name.stdout" "$out/$name.stderr" >&2
		fail "$name exited with status $rc, expected 66"
	}
	[ ! -s "$out/$name.stdout" ] || fail "$name wrote unexpected stdout"
	grep -Eqi 'ThreadSanitizer.*data race' "$out/$name.stderr" || fail "$name lacks a data-race report"
	check_accesses "$backend" "$name" "$family"
}

check_bridge_registers()
{
	name=$1
	# The global_scalar fixture reads int64; unused byte-access bridges may be stripped.
	"$objdump" --disassemble-symbols=_meh.tsan.read8.bridge "$out/bin/$name" >"$out/$name.bridge.dis" \
		|| fail "$name TSan bridge disassembly failed"
	grep -Fq '_meh.tsan.read8.bridge' "$out/$name.bridge.dis" || fail "$name TSan bridge symbol is missing"
	if grep -Eq '(^|[ ,{])([xw]18)([ ,}])' "$out/$name.bridge.dis"; then
		cat "$out/$name.bridge.dis" >&2
		fail "$name TSan bridge uses reserved register 18"
	fi
}

for backend in llvm darwin-arm64; do
	for family in global_scalar global_interface class_leaf nested_record atomic indexed_list foreach_list raw_overlap; do
		for kind in safe race; do
			stage_source "$backend" "$family" "$kind"
			name=$backend-$family-$kind
			build "$backend" "$name" "$out/fixtures/$name/main.meh" yes
			if [ "$backend" = darwin-arm64 ] && [ "$family" = global_scalar ] && [ "$kind" = safe ]; then
				check_bridge_registers "$name"
			fi
			if [ "$kind" = safe ]; then run_safe "$backend" "$name" "$family"; else run_race "$backend" "$name" "$family"; fi
		done
	done
	# Exercise allocation shadow lifetimes and descriptor reuse after normal
	# completion or cancellation. Both retain the strict zero-leak check.
	for family in runtime_alloc_boundaries compound_field_cancel timed_join; do
		name=$backend-$family-safe
		build "$backend" "$name" "$root/tests/lang/$family.meh" yes
		run_safe "$backend" "$name" "$family"
	done
done

stage_source darwin-arm64 indexed_list safe
build darwin-arm64 normal-direct "$out/fixtures/darwin-arm64-indexed_list-safe/main.meh" no
nm "$out/bin/normal-direct" >"$out/normal-direct.symbols" || fail 'could not inspect normal direct symbols'
if grep -qi '__tsan' "$out/normal-direct.symbols"; then fail 'normal direct build contains TSan symbols'; fi

echo 'direct_tsan_test: eleven protected controls passed on LLVM and direct; sixteen races reported; normal direct build is unsanitized'

#!/bin/sh
# Reuse capability lifetime controls and cross a descriptor word boundary.
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:-${MEH:-$root/mehc/mehc}}
work=$(mktemp -d "${TMPDIR:-/tmp}/meh-native-has.XXXXXX")
trap 'rm -rf "$work"' EXIT HUP INT TERM
mkdir "$work/runtime" "$work/namespace" "$work/wide"
cp "$root/tests/capabilities/runtime/main.meh" "$work/runtime/main.meh"
cp -R "$root/tests/toolchain/fixtures/interface_namespace/." "$work/namespace/"
{
	printf '@mod aaacapwide\n'
	for index in $(seq 0 69); do
		name=$(printf 'I%02d' "$index")
		case "$index" in
			0) printf 'interface %s { fn A() int64 }\n' "$name" ;;
			63) printf 'interface %s { fn D() int64 }\n' "$name" ;;
			64) printf 'interface %s { fn B() int64 }\n' "$name" ;;
			69) printf 'interface %s { fn C() int64 }\n' "$name" ;;
			*) printf 'interface %s {}\n' "$name" ;;
		esac
	done
	cat <<'MEH'
capability Wide { I00 I63 I64 I69 }
capability Empty { I01 }
class Full { fn A() int64 { ret 1 }; fn B() int64 { ret 2 }; fn C() int64 { ret 3 }; fn D() int64 { ret 4 } }
class MissingLow { fn A() int64 { ret 1 }; fn B() int64 { ret 2 }; fn C() int64 { ret 3 } }
class MissingHigh { fn A() int64 { ret 1 }; fn B() int64 { ret 2 }; fn D() int64 { ret 4 } }
fn view(kind:int64) I01
{
 if kind == 0 { ret new Full }
 if kind == 1 { ret new MissingLow }
 ret new MissingHigh
}
fn main()
{
 if !(view(0) has Wide) { exit(1) }
 if view(1) has Wide or view(2) has Wide { exit(2) }
 if view(1) has I63 or !(view(1) has I69) { exit(3) }
 if !(view(2) has I63) or view(2) has I69 { exit(4) }
 zero:I01 = nil
 if zero has Empty or nil has Empty { exit(5) }
 if !(view(2) has Empty) { exit(6) }
 full = new Full
 first:I01 = full
 last:I69 = full
 if !(first has Wide) or !(last has Wide) or last.C() != 3 { exit(7) }
 println("CAP-1 wide ok")
}
MEH
} > "$work/wide/main.meh"
export CC="$work/no-c-compiler" CXX="$work/no-cxx-compiler"
for backend in native llvm; do
	selection=
	[ "$backend" != llvm ] || selection=llvm
	for fixture in runtime wide namespace; do
		output="$work/$fixture-$backend"
		MEH_BACKEND="$selection" MEH_CACHE_DIR="$work/cache" "$compiler" build "$work/$fixture/main.meh" \
			--stdlib "$root/stdlib" --runtime full --static-runtime --static-stdlib \
			-o "$output" >"$output.build.log" 2>&1 \
			|| { cat "$output.build.log" >&2; exit 1; }
		MEH_LEAK=1 perl -e 'alarm 10; exec @ARGV' "$output" >"$output.out" 2>"$output.err" \
			|| { cat "$output.out" "$output.err" >&2; exit 1; }
		grep -q '^meh leak report: 0 object(s) never freed' "$output.err" \
			|| { cat "$output.err" >&2; exit 1; }
		if [ "$backend" = llvm ]; then cmp "$work/$fixture-native.out" "$output.out"; fi
	done
done
echo 'native has: capability lifetimes, nils, callable classes, wide masks and interface namespaces match LLVM with zero leaks'

#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:-${MEHC:-$root/build/darwin-arm64/mehc}}
stdlib=${2:-$root/stdlib}
libraries=${3:-${MEH_NATIVE_LIBRARY_DIR:-$(dirname -- "$compiler")}}
baseline=${4:-${MEH_BASELINE_COMPILER:-}}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
case "$libraries" in /*) ;; *) libraries="$PWD/$libraries" ;; esac
case "$baseline" in ''|/*) ;; *) baseline="$PWD/$baseline" ;; esac
[ "$(uname -s):$(uname -m)" = Darwin:arm64 ] || exit 0
tmp=$(mktemp -d /tmp/meh-typed-scalar.XXXXXX)
cleanup() {
	status=$?
	if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Typed scalar artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
fail() { printf 'typed scalar: %s\n' "$*" >&2; exit 1; }
timeout=$(command -v gtimeout || command -v timeout || true)
[ -n "$timeout" ] && [ -x "$compiler" ] && [ -d "$stdlib" ] || fail 'compiler, standard library and timeout are required'
[ -f "$libraries/libmeh_runtime.dylib" ] && [ -f "$libraries/libmeh_std.dylib" ] || fail 'provide an existing RT/Std pair as argument 3 or MEH_NATIVE_LIBRARY_DIR'
[ -z "$baseline" ] || [ -x "$baseline" ] || fail 'baseline compiler is not executable'
mkdir "$tmp/libraries"
cp "$libraries/libmeh_runtime.dylib" "$libraries/libmeh_std.dylib" "$tmp/libraries/"
export DYLD_LIBRARY_PATH="$tmp/libraries" LIBRARY_PATH="$tmp/libraries"
export MEH_BACKEND= MEH_TRACE_PHASES=1
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/leak.expected"
: > "$tmp/empty.expected"
project() {
	mkdir "$tmp/$1"
	cat > "$tmp/$1/mehkfile" <<'MEH'
@inc mehk
fn targets()
{
	p = mehk.Project("example.com/native/typed-scalar")
	b = p.Binary("probe")
	b.Source("main.meh")
	mehk.AddProject(p)
}
MEH
}
build() {
	tool=$1; directory=$2; log=$3; shift 3
	if ! MEH_CACHE_DIR="$tmp/cache" "$timeout" -k 5 90 "$tool" build "$directory" \
		--stdlib "$stdlib" --runtime full --debug-info --strip never --force --verbose "$@" > "$log" 2>&1; then
		cat "$log" >&2; fail "build failed: $directory"
	fi
}
run() {
	executable=$1; expected=$2; prefix=$3
	status=0
	MEH_LEAK=1 MEHPROCS=1 "$timeout" -k 5 30 "$executable" > "$prefix.stdout" 2> "$prefix.stderr" || status=$?
	[ "$status" = "$expected" ] || { cat "$prefix.stdout" "$prefix.stderr" >&2; fail "execution returned $status instead of $expected"; }
	cmp "$tmp/empty.expected" "$prefix.stdout"
	cmp "$tmp/leak.expected" "$prefix.stderr"
}
native() {
	grep -Eq '^MEH_METRIC 1 modules .* arm64-object-native$' "$1" || fail 'typed module producer was not selected'
	grep -Eq '^MEH_PHASE END .* ok .* arm64-object$' "$1" || fail 'native object construction was not completed'
	if grep -Eq '(^|/)llvm-mc .*filetype=obj' "$1"; then fail 'primary source object used LLVM MC'; fi
}
project native
cp "$root/tests/toolchain/fixtures/darwin_arm64_typed_scalar/main.meh" "$tmp/native/main.meh"
build "$compiler" "$tmp/native" "$tmp/native.log"
native "$tmp/native.log"
[ ! -e "$tmp/native/probe.s" ] || fail 'unrequested assembly sidecar was emitted'
run "$tmp/native/probe" 0 "$tmp/native"
# Formatting is optional output: it must not become the source object input.
build "$compiler" "$tmp/native" "$tmp/sidecar.log" --emit-asm
native "$tmp/sidecar.log"
grep -Fq '.section __DWARF,__debug_line,regular,debug' "$tmp/native/probe.s" || fail 'typed source line data missing'
if grep -Eq '^[[:space:]]*\.(file|loc|cfi_[a-z_]+)([[:space:]]|$)' "$tmp/native/probe.s"; then fail 'assembler-owned debug/unwind directive remains'; fi
clang=$(xcrun --find clang)
sdk=$(xcrun --sdk macosx --show-sdk-path)
: > "$tmp/sidecar.link.log"
if ! "$clang" -isysroot "$sdk" -target arm64-apple-macos11 -c "$tmp/native/probe.s" -o "$tmp/sidecar.o" > "$tmp/sidecar.assemble.log" 2>&1 ||
	! "$clang" -isysroot "$sdk" -target arm64-apple-macos11 "$tmp/sidecar.o" "$tmp/libraries/libmeh_runtime.dylib" \
	"$tmp/libraries/libmeh_std.dylib" -Wl,-rpath,"$tmp/libraries" -o "$tmp/sidecar" > "$tmp/sidecar.link.log" 2>&1; then
	cat "$tmp/sidecar.assemble.log" "$tmp/sidecar.link.log" >&2; fail 'independent sidecar assembly/link failed'
fi
run "$tmp/sidecar" 0 "$tmp/sidecar"
dwarfdump=$(xcrun --find dwarfdump)
if ! "$timeout" -k 5 30 "$dwarfdump" --verify "$tmp/native/probe.dSYM" > "$tmp/dwarf.log" 2>&1; then
	cat "$tmp/dwarf.log" >&2; fail 'native DWARF verification failed'
fi
project operators
cat > "$tmp/operators/main.meh" <<'MEH'
@mod scalar_operators
const Highest:uint64 = 0xffffffffffffffff
fn add(a:int64,b:int64) int64 { ret a + b }
fn sub(a:int64,b:int64) int64 { ret a - b }
fn mul(a:int64,b:int64) int64 { ret a * b }
fn shift(a:int64,b:int64) int64 { ret a >> b }
fn unsignedDivide(a:uint64,b:uint64) uint64 { ret a / b }
fn unsignedLess(a:uint64,b:uint64) bool { ret a < b }
fn flag(value:bool) bool { ret value }
fn main() int64
{
	if add(9223372036854775807,1) != -9223372036854775808 { ret 1 }
	if sub(-9223372036854775808,1) != 9223372036854775807 { ret 2 }
	if mul(9223372036854775807,2) != -2 { ret 3 }
	if shift(-17,65) != -9 or shift(-1,-1) != -1 { ret 4 }
	if unsignedDivide(Highest,2) != 9223372036854775807 { ret 5 }
	if unsignedLess(Highest,1) or !unsignedLess(1,Highest) { ret 6 }
	if !flag(true) or flag(false) { ret 7 }
	ret 0
}
MEH
build "$compiler" "$tmp/operators" "$tmp/operators.log"
native "$tmp/operators.log"
run "$tmp/operators/probe" 0 "$tmp/operators"
# Source diagnostics make left-to-right argument evaluation observable without
# introducing foreign code or mutable globals into the scalar module.
project order
cat > "$tmp/order/main.meh" <<'MEH'
@mod scalar_order
fn firstFailure(value:int64) int64 { ret 1 / value }
fn secondFailure(value:int64) int64 { ret 2 / value }
fn consume(a:int64,b:int64) int64 { ret a + b }
fn main() int64 { ret consume(firstFailure(0),secondFailure(0)) }
MEH
build "$compiler" "$tmp/order" "$tmp/order.log"
native "$tmp/order.log"
status=0
MEH_LEAK=0 "$timeout" -k 5 30 "$tmp/order/probe" > "$tmp/order.stdout" 2> "$tmp/order.stderr" || status=$?
[ "$status" != 0 ] && [ "$status" != 124 ] || fail 'expected checked division failure'
grep -Fq 'main.meh:2' "$tmp/order.stderr" || { cat "$tmp/order.stderr" >&2; fail 'argument evaluation did not trap in its first argument'; }
project fallback
cat > "$tmp/fallback/main.meh" <<'MEH'
@mod scalar_fallback
fn choose(value:int64) int64
{
	message = "legacy fallback"
	if value > 0 { _ = message }
	ret value
}
fn main() int64 { ret choose(3) - 3 }
MEH
project constant-shadow
cp "$root/tests/toolchain/fixtures/darwin_arm64_typed_constant_shadow/main.meh" "$tmp/constant-shadow/main.meh"
for scenario in fallback; do
	directory="$tmp/$scenario"
	build "$compiler" "$directory" "$tmp/$scenario.log" --emit-asm
	grep -Eq '^MEH_METRIC 0 modules .* arm64-scalar-ineligible-' "$tmp/$scenario.log" || fail "$scenario did not select the general producer"
	native "$tmp/$scenario.log"
	expected=0
	run "$directory/probe" "$expected" "$tmp/$scenario"
	if [ -n "$baseline" ]; then
		cp "$directory/probe.s" "$tmp/$scenario.candidate.s"
		build "$baseline" "$directory" "$tmp/$scenario.baseline.log" --emit-asm
		cmp "$tmp/$scenario.candidate.s" "$directory/probe.s"
		run "$directory/probe" "$expected" "$tmp/$scenario.baseline"
	fi
done
build "$compiler" "$tmp/constant-shadow" "$tmp/constant-shadow.log" --emit-asm
native "$tmp/constant-shadow.log"
run "$tmp/constant-shadow/probe" 0 "$tmp/constant-shadow"
printf 'Typed scalar source: native object selection, operators, evaluation order, leaks, DWARF, sidecar execution and general producer passed\n'

#!/bin/sh
set -eu
mehc=${1:?compiler executable required}
stdlib=${2:?standard library directory required}
provider=${MEH_SHARED_BACKEND:-llvm}
case "$provider" in llvm|darwin-arm64) ;; *) printf 'unsupported shared backend: %s\n' "$provider" >&2; exit 1 ;; esac
case "$mehc" in /*) ;; *) mehc="$PWD/$mehc" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
[ "$(uname -s)" = Darwin ] && [ "$(uname -m)" = arm64 ] || exit 0
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-shared-c-abi.XXXXXX")
cleanup()
{
	status=$?
	if [ "$status" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$tmp"; else printf 'Shared C ABI artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
fail() { printf 'shared C ABI: %s\n' "$*" >&2; exit 1; }
# A compiler-layout project builds its own provider from the selected SDK.
# Keep both consumers on that provider so a developer's installation cannot
# supply the runtime by accident or prevent the ABI assertions from running.
mkdir -p "$tmp/provider/mehc"
ln -s "$stdlib" "$tmp/provider/stdlib"
cat > "$tmp/provider/mehc/mehkfile" <<'MEH'
@inc mehk
fn targets()
{
	p = mehk.Project("example.com/abi/provider")
	b = p.Binary("probe")
	b.Source("main.meh")
	mehk.AddProject(p)
}
MEH
printf 'fn main() {}\n' > "$tmp/provider/mehc/main.meh"
MEH_BACKEND="${provider#darwin-arm64}" MEH_CACHE_DIR="$tmp/provider-cache" gtimeout -k 5 150 "$mehc" build "$tmp/provider/mehc" --stdlib "$stdlib" --shared-runtime external --static-stdlib --force > "$tmp/provider.log" 2>&1 || { cat "$tmp/provider.log" >&2; fail 'could not build the shared runtime fixture'; }
export DYLD_LIBRARY_PATH="$tmp/provider/mehc/darwin-arm64/auto"
[ -f "$DYLD_LIBRARY_PATH/libmeh_runtime.dylib" ] || fail 'shared runtime fixture missing'
mkdir -p "$tmp/library" "$tmp/consumer"
cat > "$tmp/library/mehkfile" <<'MEH'
@inc mehk
fn targets()
{
	p = mehk.Project("example.com/abi/shared-c")
	l = p.SharedLibrary("shared")
	l.Source("exports.meh")
	mehk.AddProject(p)
}
MEH
cat > "$tmp/library/exports.meh" <<'MEH'
@mod shared
struct SharedPair { left:int64; right:int64 }
struct SharedFloats { a:float64; b:float64 }
struct SharedNested { first:SharedFloats; second:SharedFloats }
struct SharedOpaque { value:chan[chan[int64]]; storage:buffer; lock:mutex; group:waitgroup }
fn OpaqueZero() SharedOpaque { ret new SharedOpaque }
fn Pair(value:int64) SharedPair { ret new SharedPair{left:value + 1, right:value + 2} }
fn Forward(value:int64) SharedPair { ret shared.Pair(value) }
fn Sum(value:SharedPair) int64 { ret value.left + value.right }
fn Borrow(value:borrow[SharedPair]) borrow(value) SharedPair { ret value }
fn Mixed(value:int64) int64, bool, float64 { ret value + 3, true, 2.5 }
fn Bits(value:bool) bool, bool { ret !value, value }
extern fn signed8() int8
extern fn unsigned8() uint8
extern fn signed16() int16
extern fn unsigned16() uint16
extern fn signed32() int32
extern fn unsigned32() uint32
extern fn cBool() bool
fn NarrowResults() bool
{
	ret signed8() == -128 and unsigned8() == 255 and signed16() == -32768 and unsigned16() == 65535 and
		signed32() == -2147483648 and unsigned32() == 4294967295 and cBool()
}
fn Truth(value:int64) bool { ret value != 0 }
fn Invert(value:bool) bool { ret !value }
fn Floats(value:float64) SharedNested
{
	ret new SharedNested{first:new SharedFloats{a:value + 1.0, b:value + 2.0}, second:new SharedFloats{a:value + 3.0, b:value + 4.0}}
}
fn Five(value:float64) SharedNested, float64 { ret Floats(value), value + 5.0 }
MEH
cat > "$tmp/library/scalars.c" <<'C'
#include <stdint.h>
#include <stdbool.h>
int8_t signed8(void) { return INT8_MIN; }
uint8_t unsigned8(void) { return UINT8_MAX; }
int16_t signed16(void) { return INT16_MIN; }
uint16_t unsigned16(void) { return UINT16_MAX; }
int32_t signed32(void) { return INT32_MIN; }
uint32_t unsigned32(void) { return UINT32_MAX; }
bool cBool(void) { return true; }
C
MEH_BACKEND="${provider#darwin-arm64}" MEH_CACHE_DIR="$tmp/library-cache" gtimeout -k 5 150 "$mehc" build "$tmp/library" -o "$tmp/library/libshared.dylib" --stdlib "$stdlib" --shared-runtime external --static-stdlib --force > "$tmp/library/build.log" 2>&1 || { cat "$tmp/library/build.log" >&2; fail "$provider library build failed"; }
if [ "$provider" = darwin-arm64 ]; then
	MEH_BACKEND="${provider#darwin-arm64}" MEH_CACHE_DIR="$tmp/library-cache" gtimeout -k 5 150 "$mehc" build "$tmp/library" -o "$tmp/library/libshared.dylib" --stdlib "$stdlib" --shared-runtime external --static-stdlib --force --verbose > "$tmp/library/warm.log" 2>&1 || { cat "$tmp/library/warm.log" >&2; fail 'direct shared warm build failed'; }
	if grep -Eq '(^|/)(llvm-mc|opt|llc)( |$)' "$tmp/library/warm.log"; then fail 'warm direct shared build invoked an LLVM code generator'; fi
	mkdir -p "$tmp/rejected"
	cp "$tmp/library/mehkfile" "$tmp/rejected/mehkfile"
	cat > "$tmp/rejected/exports.meh" <<'MEH'
@mod shared
union UnsupportedBits { integer:int64; number:float64 }
struct UnsupportedRecord { value:UnsupportedBits }
fn Unsupported(value:UnsupportedRecord) int64 { ret 0 }
MEH
	if MEH_BACKEND="${provider#darwin-arm64}" MEH_CACHE_DIR="$tmp/rejected-cache" gtimeout -k 5 90 "$mehc" build "$tmp/rejected" -o "$tmp/rejected/libshared.dylib" --stdlib "$stdlib" --shared-runtime external --static-stdlib --force > "$tmp/rejected/build.log" 2>&1; then
		fail 'unsupported shared export succeeded'
	else
		rc=$?
		[ "$rc" = 1 ] || { cat "$tmp/rejected/build.log" >&2; fail "unsupported shared export failed with exit $rc"; }
	fi
	grep -Fq "library export 'Unsupported' at $tmp/rejected/exports.meh:4" "$tmp/rejected/build.log" || { cat "$tmp/rejected/build.log" >&2; fail 'unsupported shared export lacks source diagnostic'; }
fi
cat > "$tmp/consumer.c" <<'C'
#include "shared.h"
#include <stdio.h>
#include <string.h>
int main(void)
{
	if (!shared_narrowResults()) return 8;
	for (int i = 0; i < 10000; ++i) {
		bool truth = shared_truth(i), inverse = shared_invert(i % 2);
		unsigned char truth_byte, inverse_byte;
		memcpy(&truth_byte, &truth, sizeof truth_byte);
		memcpy(&inverse_byte, &inverse, sizeof inverse_byte);
		if (truth_byte != (i != 0) || inverse_byte != !(i % 2)) return 9;
		SharedPair pair = shared_pair(i);
		if (pair.left != i + 1 || pair.right != i + 2 || shared_sum(pair) != 2 * i + 3) return 1;
		SharedPair copy = shared_borrow(pair);
		if (copy.left != pair.left || copy.right != pair.right) return 2;
		copy = shared_forward(i);
		if (copy.left != i + 1 || copy.right != i + 2) return 3;
		shared_mixed_result mixed = shared_mixed(i);
		if (mixed.f0 != i + 3 || !mixed.f1 || mixed.f2 != 2.5) return 4;
		shared_bits_result bits = shared_bits(i % 2);
		if (bits.f0 != !(i % 2) || bits.f1 != (i % 2)) return 5;
		SharedNested floats = shared_floats(i + 0.25);
		if (floats.first.a != i + 1.25 || floats.first.b != i + 2.25 || floats.second.a != i + 3.25 || floats.second.b != i + 4.25) return 6;
		shared_five_result five = shared_five(i + 0.25);
		if (five.f0.first.a != i + 1.25 || five.f0.second.b != i + 4.25 || five.f1 != i + 5.25) return 7;
	}
	puts("shared C ABI ok");
	return 0;
}
C
gtimeout -k 2 20 clang -I"$tmp/library" "$tmp/consumer.c" "$tmp/library/libshared.dylib" -Wl,-rpath,"$tmp/library" -o "$tmp/consumer-c" > "$tmp/link.log" 2>&1 || { cat "$tmp/link.log" >&2; fail 'C consumer link failed'; }
printf 'shared C ABI ok\n' > "$tmp/expected"
if gtimeout -k 2 10 "$tmp/consumer-c" > "$tmp/stdout" 2> "$tmp/stderr"; then :
else rc=$?; cat "$tmp/stdout" "$tmp/stderr" >&2; fail "C consumer failed (exit $rc)"; fi
cmp "$tmp/expected" "$tmp/stdout" || fail 'C stdout differs'
[ ! -s "$tmp/stderr" ] || { cat "$tmp/stderr" >&2; fail 'C unexpected stderr'; }
cat > "$tmp/consumer/main.meh" <<'MEH'
@dynlib "../library/libshared.dylib"
struct SharedPair { left:int64; right:int64 }
struct SharedFloats { a:float64; b:float64 }
struct SharedNested { first:SharedFloats; second:SharedFloats }
extern fn Pair(value:int64) SharedPair
extern fn Sum(value:SharedPair) int64
extern fn Borrow(value:borrow[SharedPair]) borrow(value) SharedPair
extern fn Mixed(value:int64) int64, bool, float64
extern fn Bits(value:bool) bool, bool
extern fn Five(value:float64) SharedNested, float64
fn main() int64
{
	for i = 0; i < 10000; i += 1
	{
		pair = Pair(i)
		if pair.left != i + 1 or pair.right != i + 2 or Sum(pair) != 2 * i + 3 { ret 1 }
		copy = Borrow(pair)
		if copy.left != pair.left or copy.right != pair.right { ret 2 }
		value, flag, number = Mixed(i)
		if value != i + 3 or !flag or number != 2.5 { ret 3 }
		first, second = Bits(i % 2 != 0)
		if first != (i % 2 == 0) or second != (i % 2 != 0) { ret 4 }
		floats, tail = Five(float64(i) + 0.25)
		if floats.first.a != float64(i) + 1.25 or floats.second.b != float64(i) + 4.25 or tail != float64(i) + 5.25 { ret 5 }
	}
	println("shared C ABI ok")
	ret 0
}
MEH
MEH_BACKEND=llvm MEH_CACHE_DIR="$tmp/consumer-cache" gtimeout -k 5 150 "$mehc" build "$tmp/consumer/main.meh" -o "$tmp/consumer-meh" --stdlib "$stdlib" --shared-runtime external --static-stdlib --force > "$tmp/consumer.log" 2>&1 || { cat "$tmp/consumer.log" >&2; fail 'Meh consumer build failed'; }
if gtimeout -k 2 10 "$tmp/consumer-meh" > "$tmp/meh.stdout" 2> "$tmp/meh.stderr"; then :
else rc=$?; cat "$tmp/meh.stdout" "$tmp/meh.stderr" >&2; fail "Meh consumer failed (exit $rc)"; fi
cmp "$tmp/expected" "$tmp/meh.stdout" || fail 'Meh stdout differs'
[ ! -s "$tmp/meh.stderr" ] || { cat "$tmp/meh.stderr" >&2; fail 'Meh unexpected stderr'; }
printf 'shared C ABI: record copies, borrowed parameters/results, private forwarding, packed booleans, mixed tuples and nested four/five-float results pass; Meh aliases retain their private ABI\n'

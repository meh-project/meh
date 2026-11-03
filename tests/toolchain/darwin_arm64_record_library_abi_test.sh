#!/bin/sh
set -eu
mehc=${1:?compiler executable required}
stdlib=${2:?standard library directory required}
kind=${MEH_RECORD_LIBRARY_KIND:-static}
case "$kind" in static) extension=a ;; shared) extension=dylib ;; *) printf 'unsupported record library kind: %s\n' "$kind" >&2; exit 1 ;; esac
case "$mehc" in /*) ;; *) mehc="$PWD/$mehc" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
[ "$(uname -s)" = Darwin ] && [ "$(uname -m)" = arm64 ] || exit 0
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-record-library.XXXXXX")
cleanup() {
	rc=$?
	wait || true
	if [ "$rc" -eq 0 ]; then rm -rf "$tmp"; else printf 'record library ABI artifacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
fail() { printf 'record library ABI: %s\n' "$*" >&2; exit 1; }
mkdir -p "$tmp/library"
if [ "$kind" = shared ]; then
	cat > "$tmp/library/mehkfile" <<'MEH'
@inc mehk
fn targets()
{
	p = mehk.Project("example.com/abi/records")
	l = p.SharedLibrary("records")
	l.Source("exports.meh")
	mehk.AddProject(p)
}
MEH
fi
cat > "$tmp/library/exports.meh" <<'MEH'
@mod probe
struct RecordPair { left:int64; right:int64 }
struct RecordMixed { first:bool; number:int64; last:bool }
struct RecordLarge { first:int64; second:int64; third:int64 }
struct RecordFloat { a:float64; b:float64; c:float64; d:float64 }
struct RecordFloatLarge { a:float64; b:float64; c:float64; d:float64; e:float64 }
struct RecordNarrow { a:int8; b:uint16; c:int32; d:uint64 }
struct RecordBits { a:bool; b:bool }
struct RecordOne { value:float32 }
struct RecordFloatPair { a:float64; b:float64 }
struct RecordNested { pair:RecordPair; bits:RecordBits }
struct RecordDeep { child:RecordNested; tail:int64 }
struct RecordTiny { bits:RecordBits; last:bool }
struct RecordFloatNested { first:RecordFloatPair; second:RecordFloatPair }
struct RecordFloatFive { child:RecordFloatNested; tail:float64 }
struct RecordStrings { name:string; problem:error; number:int64; flag:bool }
struct RecordStringSmall { name:string; flag:bool }
struct RecordStringNested { child:RecordStrings; label:string }
mut ClassRecordDeaths:int64
class ClassRecordPayload
{
	value:int64; extra:int64; last:int64
	fn init(value:int64) { self.value = value; self.extra = value + 1; self.last = value + 2 }
	fn deinit() { ClassRecordDeaths += 1 }
}
struct RecordClassSmall { payload:ClassRecordPayload }
struct RecordClass { flag:bool; payload:ClassRecordPayload; tail:int64 }
struct RecordClassNested { child:RecordClass; tail:int64 }
fn ClassSmall(value:int64) RecordClassSmall { ret new RecordClassSmall{payload:new ClassRecordPayload(value)} }
fn ClassMixed(value:int64) RecordClass { ret new RecordClass{flag:true, payload:new ClassRecordPayload(value), tail:value + 3} }
fn ClassNested(value:int64) RecordClassNested { ret new RecordClassNested{child:ClassMixed(value), tail:value + 4} }
fn ClassZero() RecordClassNested { ret new RecordClassNested }
fn ClassRead(value:borrow[ClassRecordPayload]) int64 { ret value.value + value.extra + value.last }
fn ClassBorrow(value:borrow[RecordClass]) borrow(value) RecordClass { ret value }
fn ClassEcho(value:RecordClass) RecordClass { ret value }
fn ClassRecordRead(value:borrow[RecordClass]) int64 { ret ClassRead(value.payload) + value.tail }
fn ClassSmallDrop(value:RecordClassSmall) {}
fn ClassDrop(value:RecordClass) {}
fn ClassNestedDrop(value:RecordClassNested) {}
fn ClassCount() int64 { ret ClassRecordDeaths }
fn Strings(value:int64) RecordStrings
{
	ret new RecordStrings{name:"name " + int64(7).str(), problem:error("error " + int64(7).str()), number:value, flag:true}
}
fn StringsBorrow(value:borrow[RecordStrings]) borrow(value) RecordStrings { ret value }
@manual
fn StringsManual(value:RecordStrings) int64 { ret len(value.name) + value.number }
fn StringsTuple(value:borrow[RecordStrings], problem:error) borrow(value) RecordStrings, bool, float64 { ret value, problem != nil, 2.5 }
fn StringsNested(value:RecordStrings) RecordStringNested { ret new RecordStringNested{child:value, label:"label " + int64(7).str()} }
fn StringsNestedBorrow(value:borrow[RecordStringNested]) borrow(value) RecordStringNested { ret value }
@manual
fn StringsNestedRead(value:RecordStringNested) int64 { ret len(value.child.name) + len(value.label) }
fn StringsNestedEcho(value:RecordStringNested) RecordStringNested { ret value }
fn StringsSmall() RecordStringSmall { ret new RecordStringSmall{name:"small " + int64(7).str(), flag:true} }
fn StringsSmallRead(value:borrow[RecordStringSmall]) int64 { ret len(value.name) }
fn StringsZero() RecordStringNested { ret new RecordStringNested }
fn StringsDrop(value:RecordStrings) {}
mut Deaths:int64
interface RecordLibrarySource { fn read() int64 }
struct RecordInterfaceBox { source:RecordLibrarySource; tail:int64 }
struct RecordInterfaceNested { child:RecordInterfaceBox; flag:bool }
class RecordLibraryProbe
{
	value:int64
	fn init(value:int64) { self.value = value }
	fn read() int64 { ret self.value }
	fn deinit() { Deaths += 1 }
}
fn MakeSource(value:int64) RecordLibrarySource { ret new RecordLibraryProbe(value) }
fn Count() int64 { ret Deaths }
fn InterfaceBox(value:int64) RecordInterfaceBox { ret new RecordInterfaceBox{source:MakeSource(value), tail:value + 1} }
fn InterfaceBoxRead(value:borrow[RecordInterfaceBox]) int64 { ret value.source.read() + value.tail }
fn InterfaceBoxBorrow(value:borrow[RecordInterfaceBox]) borrow(value) RecordInterfaceBox { ret value }
fn InterfaceBoxEcho(value:RecordInterfaceBox) RecordInterfaceBox { ret value }
fn InterfaceBoxDrop(value:RecordInterfaceBox) {}
fn InterfaceNested(value:int64) RecordInterfaceNested { ret new RecordInterfaceNested{child:InterfaceBox(value), flag:true} }
fn InterfaceNestedRead(value:borrow[RecordInterfaceNested]) int64 { ret value.child.source.read() + value.child.tail }
fn InterfaceNestedEcho(value:RecordInterfaceNested) RecordInterfaceNested { ret value }
fn InterfaceNestedDrop(value:RecordInterfaceNested) {}
fn MakeBuffer() buffer { value = new buffer(1); value.appendByte(77); ret value }
fn BufferRecord(value:RecordPair, bytes:buffer) RecordPair, buffer
{
	ret new RecordPair{left:value.left + bytes.len(), right:value.right}, bytes
}
fn BufferSize(value:buffer) int64 { ret value.len() }
fn DropBuffer(value:buffer) { free(value) }
fn Nested(value:int64) RecordDeep
{
	ret new RecordDeep{child:new RecordNested{pair:new RecordPair{left:value, right:value + 1}, bits:new RecordBits{a:true, b:false}}, tail:value + 2}
}
fn NestedZero() RecordDeep { ret new RecordDeep }
fn NestedChange(value:RecordDeep) RecordDeep { value.child.pair.left += 3; ret value }
fn NestedBorrow(value:borrow[RecordDeep]) borrow(value) RecordDeep { ret value }
@manual
fn NestedManual(value:RecordDeep) int64 { ret value.child.pair.left + value.tail }
fn NestedTuple(value:borrow[RecordDeep]) borrow(value) RecordDeep, bool { ret value, true }
fn Tiny(value:RecordTiny) RecordTiny { value.bits.a = !value.bits.a; ret value }
fn TinyTuple(value:RecordTiny) bool, RecordTiny, bool { ret false, value, true }
fn NestedFloats(value:float64) RecordFloatNested
{
	ret new RecordFloatNested{first:new RecordFloatPair{a:value + 1.0, b:value + 2.0}, second:new RecordFloatPair{a:value + 3.0, b:value + 4.0}}
}
fn NestedFloatSum(a:float64, b:float64, c:float64, d:float64, e:float64, f:float64, value:RecordFloatNested, extra:float64) float64
{
	ret a + b + c + d + e + f + value.first.a + value.first.b + value.second.a + value.second.b + extra
}
fn NestedFloatFive(value:RecordFloatFive) RecordFloatFive { value.child.second.b += 1.0; ret value }
fn ReadSource(value:borrow[RecordLibrarySource]) int64 { ret value.read() }
fn DropSource(value:take RecordLibrarySource) {}
fn WithSource(value:RecordPair, source:RecordLibrarySource, extra:int64) RecordPair
{
	ret new RecordPair{left:value.left + source.read(), right:extra}
}
fn Problem() error { ret error("owned " + int64(7).str()) }
fn DropError(problem:error) {}
fn Text() string { ret "text " + int64(7).str() }
fn DropText(value:string) {}
fn WithError(value:borrow[RecordPair], problem:error) RecordFloat
{
	if problem == nil { ret new RecordFloat }
	ret new RecordFloat{a:float64(value.left), b:2.5, c:3.5, d:4.5}
}
mut Global:RecordPair = new RecordPair{left:7, right:9}
fn Pair(left:int64, right:int64) RecordPair { ret new RecordPair{left:right + 1, right:left - 1} }
fn Forward(left:int64, right:int64) RecordPair { ret probe.Pair(left, right) }
fn Snapshot() RecordPair { ret Global }
fn Change(value:int64) { Global.left = value }
fn Mixed(value:int64) RecordMixed { ret new RecordMixed{first:true, number:value, last:false} }
fn Large(value:int64) RecordLarge { ret new RecordLarge{first:value, second:value + 1, third:value + 2} }
fn Floats(value:float64) RecordFloat { ret new RecordFloat{a:value + 1.0, b:value + 2.0, c:value + 3.0, d:value + 4.0} }
fn FloatLarge(value:float64) RecordFloatLarge { ret new RecordFloatLarge{a:value + 1.0, b:value + 2.0, c:value + 3.0, d:value + 4.0, e:value + 5.0} }
fn Narrow() RecordNarrow { ret new RecordNarrow{a:-7, b:65530, c:-123456, d:uint64(18446744073709551615)} }
fn Bits(value:bool) RecordBits { ret new RecordBits{a:!value, b:value} }
fn One(value:float64) RecordOne { ret new RecordOne{value:float32(value + 3.5)} }
fn Sum(value:RecordPair) int64 { value.left += 3; ret value.left + value.right }
fn Read(value:borrow[RecordPair]) float64 { ret float64(value.left + value.right) + 0.25 }
fn Echo(value:RecordPair) RecordPair { ret value }
fn Borrow(value:borrow[RecordPair]) borrow(value) RecordPair { ret value }
@manual
fn ManualRead(value:RecordPair) int64 { ret value.left + value.right }
@manual
fn ManualTake(value:take RecordPair) RecordPair { ret value }
fn ReadLarge(value:RecordLarge, extra:int64) int64 { ret value.first + value.second + value.third + extra }
fn ReadFloatLarge(value:RecordFloatLarge) float64 { ret value.a + value.b + value.c + value.d + value.e }
fn ReadNarrow(value:RecordNarrow) bool { ret value.a == -7 and value.b == 65530 and value.c == -123456 and value.d == uint64(18446744073709551615) }
fn Six(a:int64, b:int64, c:int64, d:int64, e:int64, f:int64, value:RecordPair, flag:bool) int64
{
	result = a + b + c + d + e + f + value.left + value.right
	if flag { result += 1 }
	ret result
}
fn Seven(a:int64, b:int64, c:int64, d:int64, e:int64, f:int64, g:int64, value:RecordPair, flag:bool) int64
{
	result = a + b + c + d + e + f + g + value.left + value.right
	if flag { result += 1 }
	ret result
}
fn FloatSix(a:float64, b:float64, c:float64, d:float64, e:float64, f:float64, value:RecordFloat, extra:float64) float64
{
	ret a + b + c + d + e + f + value.a + value.b + value.c + value.d + extra
}
fn FloatFour(a:float64, b:float64, c:float64, d:float64, value:RecordFloat, extra:float64) float64
{
	ret a + b + c + d + value.a + value.b + value.c + value.d + extra
}
fn BitsStack(a:int64, b:int64, c:int64, d:int64, e:int64, f:int64, g:int64, h:int64, first:bool, value:RecordBits, last:bool) int64
{
	if !first or last or value.a or !value.b { ret -1 }
	ret a + b + c + d + e + f + g + h
}
fn Combine(first:RecordPair, second:RecordPair, floating:RecordFloat, large:RecordLarge, bits:RecordBits, narrow:RecordNarrow, one:RecordOne, extra:float64) float64
{
	if !bits.a or bits.b or !ReadNarrow(narrow) { ret -1.0 }
	ret float64(first.left + second.right + large.third) + floating.d + one.value + extra
}
fn Packed(value:bool) bool, RecordBits, bool { ret !value, new RecordBits{a:value, b:!value}, value }
fn FloatPair(value:float64) RecordFloatPair, float64, RecordOne
{
	ret new RecordFloatPair{a:value + 1.0, b:value + 2.0}, value + 3.0, new RecordOne{value:float32(value + 4.0)}
}
fn FloatFive(value:float64) RecordFloat, float64 { ret Floats(value), value + 5.0 }
fn Pairs(value:int64) RecordPair, RecordPair, bool
{
	ret new RecordPair{left:value, right:value + 1}, new RecordPair{left:value + 2, right:value + 3}, true
}
fn BorrowPairs(value:borrow[RecordPair]) borrow(value) RecordPair, borrow(value) RecordPair, bool { ret value, value, true }
fn BorrowText(value:borrow[RecordPair], text:borrow[string]) borrow(value) RecordPair, borrow(text) string { ret value, text }
fn MixedRefs(value:int64) RecordPair, RecordLibrarySource, error, float64, bool
{
	ret new RecordPair{left:value, right:value + 1}, MakeSource(value + 42), Problem(), float64(value) + 0.5, true
}
fn Many(value:int64) RecordPair, RecordPair, RecordPair, RecordPair, RecordPair, RecordPair, RecordPair, RecordPair, RecordPair
{
	ret new RecordPair{left:value, right:value + 1}, new RecordPair{left:value + 1, right:value + 2}, new RecordPair{left:value + 2, right:value + 3}, new RecordPair{left:value + 3, right:value + 4}, new RecordPair{left:value + 4, right:value + 5}, new RecordPair{left:value + 5, right:value + 6}, new RecordPair{left:value + 6, right:value + 7}, new RecordPair{left:value + 7, right:value + 8}, new RecordPair{left:value + 8, right:value + 9}
}
fn ForwardPairs(value:int64) RecordPair, RecordPair, bool { ret probe.Pairs(value) }
fn Stack(a:int64, b:int64, c:int64, d:int64, e:int64, f:int64, g:int64, h:int64, flag:bool, value:int64, last:bool) RecordMixed
{
	ret new RecordMixed{first:flag, number:a + b + c + d + e + f + g + h + value, last:last}
}
MEH
cat > "$tmp/consumer.c" <<'C'
#include "records.h"
#include <stdio.h>
#include <sys/resource.h>
#include <stdint.h>
#include <string.h>
static int text(meh_str *value, const char *expected)
{
	return value && value->refcount == 1 && value->length == strlen(expected) && !memcmp(value->data, expected, value->length);
}
int main(void)
{
	for (int i = 0; i < 500000; ++i) {
		RecordPair pair = records_pair(i, i + 10);
		if (pair.left != i + 11 || pair.right != i - 1) return 1;
		pair = records_forward(i, i + 10);
		if (pair.left != i + 11 || pair.right != i - 1) return 2;
		RecordMixed mixed = records_mixed(i);
		if (!mixed.first || mixed.number != i || mixed.last) return 3;
		RecordLarge large = records_large(i);
		if (large.first != i || large.second != i + 1 || large.third != i + 2) return 4;
		RecordFloat floats = records_floats(i + 0.25);
		if (floats.a != i + 1.25 || floats.b != i + 2.25 || floats.c != i + 3.25 || floats.d != i + 4.25) return 5;
		RecordFloatLarge more = records_floatLarge(i + 0.25);
		if (more.a != i + 1.25 || more.b != i + 2.25 || more.c != i + 3.25 || more.d != i + 4.25 || more.e != i + 5.25) return 6;
		RecordNarrow narrow = records_narrow();
		if (narrow.a != -7 || narrow.b != 65530 || narrow.c != -123456 || narrow.d != UINT64_MAX) return 7;
		RecordBits bits = records_bits(i % 2);
		if (bits.a != !(i % 2) || bits.b != (i % 2)) return 8;
		RecordOne one = records_one(i + 0.25);
		if (one.value != i + 3.75) return 9;
		mixed = records_stack(1, 2, 3, 4, 5, 6, 7, 8, true, i, false);
		if (!mixed.first || mixed.number != i + 36 || mixed.last) return 10;
		RecordPair input = {i, i + 1};
		if (records_sum(input) != 2 * i + 4 || input.left != i || input.right != i + 1) return 12;
		if (records_read(input) != 2 * i + 1.25 || records_manualRead(input) != 2 * i + 1) return 13;
		pair = records_echo(input);
		if (pair.left != i || pair.right != i + 1) return 14;
		pair = records_borrow(input);
		if (pair.left != i || pair.right != i + 1) return 15;
		pair = records_manualTake(input);
		if (pair.left != i || pair.right != i + 1) return 26;
		if (records_readLarge(large, 10) != 3 * i + 13 || !records_readNarrow(narrow)) return 16;
		if (records_readFloatLarge(more) != 5 * i + 16.25) return 27;
		if (records_six(1, 2, 3, 4, 5, 6, input, true) != 2 * i + 23) return 17;
		if (records_seven(1, 2, 3, 4, 5, 6, 7, input, true) != 2 * i + 30) return 18;
		if (records_floatSix(1, 2, 3, 4, 5, 6, floats, 7) != 4 * i + 39) return 19;
		if (records_floatFour(1, 2, 3, 4, floats, 7) != 4 * i + 28) return 20;
		RecordBits fixed_bits = {false, true};
		if (records_bitsStack(1, 2, 3, 4, 5, 6, 7, 8, true, fixed_bits, false) != 36) return 21;
		fixed_bits.a = true;
		fixed_bits.b = false;
		if (records_combine(input, input, floats, large, fixed_bits, narrow, one, 0.5) != 5 * i + 11.5) return 22;
		meh_interface source = records_makeSource(i + 7);
		pair = records_withSource(input, source, 42);
		if (pair.left != 2 * i + 7 || pair.right != 42 || records_count() != 2 * i + 1) return 23;
		meh_str *problem = records_problem();
		if (!problem || problem->refcount != 1) return 24;
		problem->refcount += 1;
		floats = records_withError(input, problem);
		if (floats.a != i || floats.b != 2.5 || floats.c != 3.5 || floats.d != 4.5 || problem->refcount != 1) return 25;
		records_dropError(problem);
		records_packed_result packed = records_packed(i % 2);
		if (packed.f0 != !(i % 2) || packed.f1.a != (i % 2) || packed.f1.b != !(i % 2) || packed.f2 != (i % 2)) return 30;
		records_floatPair_result fp = records_floatPair(i + 0.25);
		if (fp.f0.a != i + 1.25 || fp.f0.b != i + 2.25 || fp.f1 != i + 3.25 || fp.f2.value != i + 4.25) return 31;
		records_floatFive_result five = records_floatFive(i + 0.25);
		if (five.f0.a != i + 1.25 || five.f0.b != i + 2.25 || five.f0.c != i + 3.25 || five.f0.d != i + 4.25 || five.f1 != i + 5.25) return 32;
		records_pairs_result pairs = records_pairs(i);
		if (pairs.f0.left != i || pairs.f0.right != i + 1 || pairs.f1.left != i + 2 || pairs.f1.right != i + 3 || !pairs.f2) return 33;
		records_borrowPairs_result borrowed = records_borrowPairs(input);
		if (borrowed.f0.left != i || borrowed.f0.right != i + 1 || borrowed.f1.left != i || borrowed.f1.right != i + 1 || !borrowed.f2) return 34;
		meh_str *text = records_text();
		records_borrowText_result text_pair = records_borrowText(input, text);
		if (text_pair.f0.left != i || text_pair.f0.right != i + 1 || text_pair.f1 != text || text->refcount != 1) return 35;
		records_dropText(text);
		records_mixedRefs_result refs = records_mixedRefs(i);
		if (refs.f0.left != i || refs.f0.right != i + 1 || records_readSource(refs.f1) != i + 42 || !refs.f2 || refs.f2->refcount != 1 || refs.f3 != i + 0.5 || !refs.f4) return 36;
		records_dropSource(refs.f1);
		records_dropError(refs.f2);
		if (records_count() != 2 * i + 2) return 37;
		records_many_result many = records_many(i);
		RecordPair all[] = {many.f0, many.f1, many.f2, many.f3, many.f4, many.f5, many.f6, many.f7, many.f8};
		for (int n = 0; n < 9; ++n) if (all[n].left != i + n || all[n].right != i + n + 1) return 38;
		records_forwardPairs_result forwarded = records_forwardPairs(i);
		if (forwarded.f0.left != i || forwarded.f0.right != i + 1 || forwarded.f1.left != i + 2 || forwarded.f1.right != i + 3 || !forwarded.f2) return 39;
		RecordDeep deep = records_nested(i);
		if (deep.child.pair.left != i || deep.child.pair.right != i + 1 || !deep.child.bits.a || deep.child.bits.b || deep.tail != i + 2) return 40;
		RecordDeep copy = records_nestedChange(deep);
		if (copy.child.pair.left != i + 3 || deep.child.pair.left != i || copy.tail != i + 2) return 41;
		copy = records_nestedBorrow(deep);
		if (copy.child.pair.right != i + 1 || records_nestedManual(deep) != 2 * i + 2) return 42;
		records_nestedTuple_result nested_tuple = records_nestedTuple(deep);
		if (nested_tuple.f0.child.pair.left != i || !nested_tuple.f0.child.bits.a || !nested_tuple.f1) return 43;
		RecordDeep zero = records_nestedZero();
		if (zero.child.pair.left || zero.child.pair.right || zero.child.bits.a || zero.child.bits.b || zero.tail) return 44;
		RecordTiny tiny = {{true, false}, true};
		RecordTiny tiny_copy = records_tiny(tiny);
		if (tiny_copy.bits.a || tiny_copy.bits.b || !tiny_copy.last || !tiny.bits.a) return 45;
		records_tinyTuple_result tiny_tuple = records_tinyTuple(tiny);
		if (tiny_tuple.f0 || !tiny_tuple.f1.bits.a || tiny_tuple.f1.bits.b || !tiny_tuple.f1.last || !tiny_tuple.f2) return 46;
		RecordFloatNested nested_float = records_nestedFloats(i + 0.25);
		if (nested_float.first.a != i + 1.25 || nested_float.first.b != i + 2.25 || nested_float.second.a != i + 3.25 || nested_float.second.b != i + 4.25) return 47;
		if (records_nestedFloatSum(1, 2, 3, 4, 5, 6, nested_float, 7) != 4 * i + 39) return 48;
		RecordFloatFive nested_five = {nested_float, i + 5.25};
		nested_five = records_nestedFloatFive(nested_five);
		if (nested_five.child.first.a != i + 1.25 || nested_five.child.second.b != i + 5.25 || nested_five.tail != i + 5.25) return 49;
		void *buffer = records_makeBuffer();
		records_bufferRecord_result buffer_record = records_bufferRecord(input, buffer);
		if (buffer_record.f0.left != i + 1 || buffer_record.f0.right != i + 1 || buffer_record.f1 != buffer || records_bufferSize(buffer) != 1) return 50;
		records_dropBuffer(buffer);
	}
	for (int i = 0; i < 100000; ++i) {
		RecordStrings strings = records_strings(i);
		if (!text(strings.name, "name 7") || !text(strings.problem, "error 7") || strings.number != i || !strings.flag) return 51;
		RecordStrings borrowed = records_stringsBorrow(strings);
		if (borrowed.name != strings.name || borrowed.problem != strings.problem || records_stringsManual(strings) != i + 6 || !text(strings.name, "name 7")) return 52;
		records_stringsTuple_result tuple = records_stringsTuple(strings, records_problem());
		if (tuple.f0.name != strings.name || tuple.f0.problem != strings.problem || !tuple.f1 || tuple.f2 != 2.5 || !text(strings.problem, "error 7")) return 53;
		RecordStringNested nested = records_stringsNested(strings);
		if (!text(nested.child.name, "name 7") || !text(nested.child.problem, "error 7") || !text(nested.label, "label 7") || nested.child.number != i) return 54;
		RecordStringNested nested_borrowed = records_stringsNestedBorrow(nested);
		if (nested_borrowed.child.name != nested.child.name || nested_borrowed.label != nested.label || records_stringsNestedRead(nested) != 13 || !text(nested.label, "label 7") || !text(nested.child.problem, "error 7")) return 57;
		nested = records_stringsNestedEcho(nested);
		if (!text(nested.child.name, "name 7") || !text(nested.child.problem, "error 7") || !text(nested.label, "label 7") || nested.child.number != i) return 58;
		records_dropText(nested.child.name);
		records_dropError(nested.child.problem);
		records_dropText(nested.label);
		RecordStringSmall small = records_stringsSmall();
		if (!small.flag || !text(small.name, "small 7") || records_stringsSmallRead(small) != 7 || !text(small.name, "small 7")) return 55;
		records_dropText(small.name);
		records_stringsDrop(records_strings(i));
		RecordStringNested zero_strings = records_stringsZero();
		if ((zero_strings.child.name && zero_strings.child.name->length) || zero_strings.child.problem || (zero_strings.label && zero_strings.label->length) || zero_strings.child.number || zero_strings.child.flag) return 56;
		if (i < 1000) {
			RecordClassSmall small_class = records_classSmall(i);
			if (!small_class.payload || records_classRead(small_class.payload) != 3 * i + 3) return 59;
			records_classSmallDrop(small_class);
			RecordClass mixed_class = records_classMixed(i);
			if (!mixed_class.flag || !mixed_class.payload || mixed_class.tail != i + 3 || records_classCount() != 3 * i + 1) return 60;
			RecordClass borrowed_class = records_classBorrow(mixed_class);
			if (borrowed_class.payload != mixed_class.payload || records_classRecordRead(borrowed_class) != 4 * i + 6 || records_classCount() != 3 * i + 1) return 61;
			mixed_class = records_classEcho(mixed_class);
			if (records_classRead(mixed_class.payload) != 3 * i + 3) return 62;
			records_classDrop(mixed_class);
			RecordClassNested nested_class = records_classNested(i);
			if (!nested_class.child.flag || nested_class.tail != i + 4 || records_classRead(nested_class.child.payload) != 3 * i + 3) return 63;
			records_classNestedDrop(nested_class);
			if (records_classCount() != 3 * i + 3) return 64;
			RecordClassNested zero_class = records_classZero();
			if (zero_class.child.flag || zero_class.child.payload || zero_class.child.tail || zero_class.tail) return 65;
			records_classNestedDrop(zero_class);
		}
	}
	int64_t interface_deaths = records_count();
	for (int i = 0; i < 1000; ++i) {
		RecordInterfaceBox box = records_interfaceBox(i);
		if (!box.source.data || records_interfaceBoxRead(box) != 2 * i + 1 || records_count() != interface_deaths + 2 * i) return 66;
		RecordInterfaceBox borrowed_box = records_interfaceBoxBorrow(box);
		if (borrowed_box.source.data != box.source.data || records_interfaceBoxRead(borrowed_box) != 2 * i + 1 || records_count() != interface_deaths + 2 * i) return 67;
		box = records_interfaceBoxEcho(box);
		if (records_interfaceBoxRead(box) != 2 * i + 1 || records_count() != interface_deaths + 2 * i) return 68;
		records_interfaceBoxDrop(box);
		if (records_count() != interface_deaths + 2 * i + 1) return 69;
		RecordInterfaceNested nested = records_interfaceNested(i);
		if (!nested.flag || !nested.child.source.data || records_interfaceNestedRead(nested) != 2 * i + 1 || records_count() != interface_deaths + 2 * i + 1) return 70;
		nested = records_interfaceNestedEcho(nested);
		if (records_interfaceNestedRead(nested) != 2 * i + 1) return 71;
		records_interfaceNestedDrop(nested);
		if (records_count() != interface_deaths + 2 * (i + 1)) return 72;
	}
	RecordPair snapshot = records_snapshot();
	records_change(42);
	RecordPair changed = records_snapshot();
	if (snapshot.left != 7 || snapshot.right != 9 || changed.left != 42 || changed.right != 9) return 11;
	struct rusage usage;
	if (getrusage(RUSAGE_SELF, &usage) != 0) { perror("record memory measurement"); return 28; }
	if (usage.ru_maxrss > 8 * 1024 * 1024) {
		fprintf(stderr, "record copies exceed memory bound: %ld bytes\n", usage.ru_maxrss);
		return 29;
	}
	puts("record C results ok");
	return 0;
}
C
printf 'record C results ok\n' > "$tmp/expected"
check_backend() (
	backend=$1
	mkdir -p "$tmp/$backend"
	MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/$backend-cache" gtimeout -k 5 90 "$mehc" build "$tmp/library" -o "$tmp/$backend/librecords.$extension" --stdlib "$stdlib" --static-runtime --static-stdlib --force --verbose > "$tmp/$backend/build.log" 2>&1 || { cat "$tmp/$backend/build.log" >&2; fail "$backend library build failed"; }
	if [ "$backend" = darwin-arm64 ]; then
		MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/$backend-cache" gtimeout -k 5 90 "$mehc" build "$tmp/library" -o "$tmp/$backend/librecords.$extension" --stdlib "$stdlib" --static-runtime --static-stdlib --force --verbose > "$tmp/$backend/warm.log" 2>&1 || { cat "$tmp/$backend/warm.log" >&2; fail 'direct warm build failed'; }
		if grep -Eq '(^|/)(llvm-mc|opt|llc)( |$)' "$tmp/$backend/warm.log"; then fail 'warm direct library invoked an LLVM code generator'; fi
	fi
	gtimeout -k 2 20 clang -I"$tmp/$backend" "$tmp/consumer.c" "$tmp/$backend/librecords.$extension" -Wl,-rpath,"$tmp/$backend" -o "$tmp/$backend/consumer" > "$tmp/$backend/link.log" 2>&1 || { cat "$tmp/$backend/link.log" >&2; fail "$backend C consumer link failed"; }
	if gtimeout -k 2 20 "$tmp/$backend/consumer" > "$tmp/$backend/stdout" 2> "$tmp/$backend/stderr"; then :
	else
		rc=$?
		cat "$tmp/$backend/stdout" "$tmp/$backend/stderr" >&2
		fail "$backend C consumer failed (exit $rc)"
	fi
	cmp "$tmp/expected" "$tmp/$backend/stdout" || fail "$backend stdout differs"
	[ ! -s "$tmp/$backend/stderr" ] || { cat "$tmp/$backend/stderr" >&2; fail "$backend unexpected stderr"; }
)
check_backend darwin-arm64 > "$tmp/direct-check.log" 2>&1 & direct_pid=$!
check_backend llvm > "$tmp/llvm-check.log" 2>&1 & llvm_pid=$!
failed=0
wait "$direct_pid" || failed=1
wait "$llvm_pid" || failed=1
if [ "$failed" = 1 ]; then cat "$tmp/direct-check.log" "$tmp/llvm-check.log" >&2; fail 'backend checks failed'; fi
cmp "$tmp/darwin-arm64/records.h" "$tmp/llvm/records.h" || fail 'backend headers differ'
printf 'record library ABI (%s): nested value/interface fields and result tuples, string/error/class ownership, borrowed/consuming copies, register/stack boundaries, homogeneous floats, indirect buffers and private calls match both backends\n' "$kind"

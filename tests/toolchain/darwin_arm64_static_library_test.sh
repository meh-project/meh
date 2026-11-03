#!/bin/sh
set -eu
mehc=${1:?compiler executable required}
stdlib=${2:?standard library directory required}
case "$mehc" in /*) ;; *) mehc="$PWD/$mehc" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
[ "$(uname -s)" = Darwin ] && [ "$(uname -m)" = arm64 ] || exit 0
jobs=${MEH_LIBRARY_TEST_JOBS:-2}
case "$jobs" in 1|2) ;; *) printf 'MEH_LIBRARY_TEST_JOBS must be 1 or 2\n' >&2; exit 1 ;; esac
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-static-library.XXXXXX")
trap 'wait; rm -rf "$tmp"' EXIT
trap 'exit 1' HUP INT TERM
mkdir -p "$tmp/library/support" "$tmp/llvm" "$tmp/darwin-arm64" "$tmp/rejected" "$tmp/runtime"
mkdir -p "$tmp/modes"
fail() { printf 'static library test: %s\n' "$*" >&2; exit 1; }
cat > "$tmp/library/exports.meh" <<'MEH'
@mod probe
@inc ./support
mut Counter:int64 = 5
mut HandleDeaths:int64
class LibraryHandle
{
	value:int64
	label:string
	fn init(value:int64) { self.value = value; self.label = "handle " + value.str() }
	fn Read() int64 { ret self.value + len(self.label) }
	fn deinit() { HandleDeaths += 1 }
}
fn CreateHandle(value:int64) LibraryHandle { ret new LibraryHandle(value) }
fn HandleValue(value:borrow[LibraryHandle]) int64 { ret value.Read() }
fn HandleLabel(value:borrow[LibraryHandle]) string { ret value.label }
fn HandleCount() int64 { ret HandleDeaths }
fn BorrowHandle(value:borrow[LibraryHandle]) borrow(value) LibraryHandle { ret value }
fn EchoHandle(value:LibraryHandle) LibraryHandle { ret value }
fn HandlePair(value:borrow[LibraryHandle]) LibraryHandle, LibraryHandle { ret value, value }
fn NewHandlePair(value:int64) LibraryHandle, float64 { ret new LibraryHandle(value), 2.5 }
fn DropHandle(value:LibraryHandle) {}
fn ConsumeHandle(value:LibraryHandle) int64 { ret value.Read() }
fn MakeHandleList() []LibraryHandle { ret [new LibraryHandle(1), new LibraryHandle(2)] }
fn BorrowHandleList(value:borrow[[]LibraryHandle]) borrow(value) []LibraryHandle { ret value }
fn EchoHandleList(value:[]LibraryHandle) []LibraryHandle { ret value }
fn HandleListPair(value:borrow[[]LibraryHandle]) []LibraryHandle, []LibraryHandle { ret value, value }
fn HandleListItem(value:borrow[[]LibraryHandle], index:int64) LibraryHandle { ret value[index] }
fn ConsumeHandleList(value:[]LibraryHandle) int64 { ret len(value) }
fn DropHandleList(value:[]LibraryHandle) {}
fn MakeHandleMap() map[int64]LibraryHandle
{
	value = new(map[int64]LibraryHandle)
	value[1] = new LibraryHandle(3)
	value[2] = new LibraryHandle(4)
	ret value
}
fn BorrowHandleMap(value:borrow[map[int64]LibraryHandle]) borrow(value) map[int64]LibraryHandle { ret value }
fn EchoHandleMap(value:map[int64]LibraryHandle) map[int64]LibraryHandle { ret value }
fn HandleMapPair(value:borrow[map[int64]LibraryHandle]) map[int64]LibraryHandle, float64 { ret value, 2.5 }
fn HandleMapItem(value:borrow[map[int64]LibraryHandle], key:int64) LibraryHandle { ret value[key] }
fn ConsumeHandleMap(value:map[int64]LibraryHandle) int64 { ret len(value) }
fn DropHandleMap(value:map[int64]LibraryHandle) {}
fn MakeTextSet() set[string] { ret set("owned " + int64(7).str(), "other " + int64(9).str()) }
fn BorrowTextSet(value:borrow[set[string]]) borrow(value) set[string] { ret value }
fn EchoTextSet(value:set[string]) set[string] { ret value }
fn TextSetPair(value:borrow[set[string]]) set[string], set[string] { ret value, value }
fn TextSetContains(value:borrow[set[string]], text:borrow[string]) bool { ret value.contains(text) }
fn TextSetFirst(value:borrow[set[string]]) string { for text = value { ret text }; ret "" }
fn ConsumeTextSet(value:set[string]) int64 { ret len(value) }
fn DropTextSet(value:set[string]) {}
fn CreateBuffer(capacity:int64) buffer { ret new buffer(capacity) }
fn BufferLength(value:buffer) int64 { ret value.len() }
fn BufferCapacity(value:buffer) int64 { ret value.cap() }
fn AppendBuffer(value:buffer, byte:int64) { value.appendByte(byte) }
fn ResetBuffer(value:buffer) { value.reset() }
fn EchoBuffer(value:buffer) buffer { ret value }
fn BufferPair(value:buffer) buffer, float64, bool { ret value, 2.5, true }
fn BufferNine(value:buffer) buffer, int64, int64, int64, int64, int64, int64, int64, int64 { ret value, 1, 2, 3, 4, 5, 6, 7, 8 }
fn FreezeBuffer(value:buffer) []byte { ret value.freeze() }
fn DropBufferBytes(value:[]byte) {}
fn DropBuffer(value:buffer) { free(value) }
fn EmptyBuffer() buffer { value:buffer; ret value }
struct LibraryChannelPair { left:int64; right:int64 }
interface LibraryChannelSource { fn Read() int64 }
fn MakeChannel() chan[int64] { ret new(chan[int64], 2) }
fn EchoChannel(value:chan[int64]) chan[int64] { ret value }
fn ChannelTuple(value:chan[int64]) chan[int64], bool, float64 { ret value, true, 2.5 }
fn SendChannel(value:chan[int64], number:int64) { value.send(number) }
fn ReadChannel(value:chan[int64]) int64 { ret value.recv() }
fn CloseChannel(value:chan[int64]) { close(value) }
fn DropChannel(value:chan[int64]) { free(value) }
fn EmptyChannel() chan[int64] { value:chan[int64]; ret value }
fn StackChannel(a:int64, b:int64, c:int64, d:int64, e:int64, f:int64, g:int64, h:int64, first:bool, value:chan[int64], last:bool) int64
{
	if !first or last { ret -1 }
	ret a + b + c + d + e + f + g + h + value.recv()
}
fn MakeFloatChannel() chan[float64] { value = new(chan[float64], 1); value.send(1.25); ret value }
fn ReadFloatChannel(value:chan[float64]) float64 { ret value.recv() }
fn DropFloatChannel(value:chan[float64]) { free(value) }
fn MakePairChannel() chan[LibraryChannelPair] { ret new(chan[LibraryChannelPair], 2) }
fn SendPairChannel(value:chan[LibraryChannelPair], pair:LibraryChannelPair) { value.send(pair) }
fn ReadPairChannel(value:chan[LibraryChannelPair]) LibraryChannelPair { ret value.recv() }
fn DropPairChannel(value:chan[LibraryChannelPair]) { free(value) }
fn MakeHandleChannel() chan[LibraryHandle]
{
	value = new(chan[LibraryHandle], 2)
	value.send(new LibraryHandle(3))
	value.send(new LibraryHandle(4))
	ret value
}
fn ReadHandleChannel(value:chan[LibraryHandle]) LibraryHandle { ret value.recv() }
fn DropHandleChannel(value:chan[LibraryHandle]) { free(value) }
fn MakeSourceChannel() chan[LibraryChannelSource]
{
	value = new(chan[LibraryChannelSource], 2)
	value.send(new LibraryHandle(5))
	value.send(new LibraryHandle(6))
	ret value
}
fn ReadSourceChannel(value:chan[LibraryChannelSource]) LibraryChannelSource { ret value.recv() }
fn SourceValue(value:borrow[LibraryChannelSource]) int64 { ret value.Read() }
fn DropSource(value:take LibraryChannelSource) {}
fn DropSourceChannel(value:chan[LibraryChannelSource]) { free(value) }
fn MakeNestedChannel() chan[chan[int64]]
{
	value = new(chan[chan[int64]], 1)
	inner = new(chan[int64], 1)
	inner.send(41)
	value.send(inner)
	ret value
}
fn ReadNestedChannel(value:chan[chan[int64]]) int64
{
	inner = value.recv()
	number = inner.recv()
	free(inner)
	ret number
}
fn DropNestedChannel(value:chan[chan[int64]]) { free(value) }
fn StackBuffer(a:int64, b:int64, c:int64, d:int64, e:int64, f:int64, g:int64, h:int64, first:bool, value:buffer, last:bool) int64
{
	if !first or last { ret -1 }
	ret a + b + c + d + e + f + g + h + value.len()
}
fn StackHandle(a0:int64, a1:int64, a2:int64, a3:int64, a4:int64, a5:int64, a6:int64, a7:int64, flag0:bool, value:borrow[LibraryHandle], flag1:bool) int64
{
	result = a0 + a1 + a2 + a3 + a4 + a5 + a6 + a7 + value.Read()
	if flag0 { result += 1 }
	if flag1 { result += 1 }
	ret result
}
fn helper(value:int64) int64 { ret support.Offset(value) }
fn Add(left:int64, right:int64) int64 { ret helper(left) + right }
fn Increment(delta:int64) int64 { Counter += delta; ret Counter }
fn Reset() { Counter = 5 }
fn Toggle(value:bool) bool { ret !value }
fn Narrow(value:float32) float32 { ret float32(value + 0.5) }
fn NativeValue() int64 { ret staticNative() }
extern fn staticNative() int64
fn Report() { println("library runtime ok") }
fn MakeText() string { ret "owned " + int64(7).str() }
fn EchoText(value:string) string { ret value }
fn BorrowText(value:borrow[string]) borrow(value) string { ret value }
fn TextLength(value:borrow[string]) int64 { ret len(value) }
fn ConsumeLength(value:string) int64 { ret len(value) }
fn Problem(ok:bool) error { if ok { ret nil }; ret error("problem " + int64(7).str()) }
fn EchoError(value:error) error { ret value }
fn BorrowError(value:borrow[error]) borrow(value) error { ret value }
fn ErrorPresent(value:error) bool { ret value != nil }
fn ErrorFloat(first:error, second:error) float64 { ret 3.25 }
fn ConsumeError(value:error) {}
fn IntPair() int64, int64 { ret 17, 23 }
fn FloatPair() float64, float64 { ret 1.25, 2.5 }
fn MixedPair() int64, float64 { ret 17, 2.5 }
fn TupleRoundtrip() int64, float64
{
	a, b = MixedPair()
	c, d = probe.MixedPair()
	ret a + c, b + d
}
fn BoolPair() bool, bool { ret true, true }
fn FloatFour() float64, float64, float64, float64 { ret 1.25, 2.5, 3.75, 4.5 }
fn FloatFive() float64, float64, float64, float64, float64 { ret 1.25, 2.5, 3.75, 4.5, 5.25 }
fn Nine() int64, int64, int64, int64, int64, int64, int64, int64, int64 { ret 1, 2, 3, 4, 5, 6, 7, 8, 9 }
fn NineBools() bool, bool, bool, bool, bool, bool, bool, bool, bool { ret true, false, true, false, true, false, true, false, true }
fn LargeBools() bool, bool, bool, bool, bool, bool, bool, bool, bool, bool, bool, bool, bool, bool, bool, bool, bool { ret true, false, true, false, true, false, true, false, true, false, true, false, true, false, true, false, true }
fn ErrorTuple(value:error) int64, error { ret 42, value }
fn BorrowPair(value:borrow[string]) borrow(value) string, borrow(value) string { ret value, value }
fn StackError(a0:int64, a1:int64, a2:int64, a3:int64, a4:int64, a5:int64, a6:int64, a7:int64, flag0:bool, problem:error, flag1:bool) int64
{
	value = a0 + a1 + a2 + a3 + a4 + a5 + a6 + a7
	if flag0 { value += 1 }
	if flag1 { value += 1 }
	if problem != nil { value += 1 }
	ret value
}
fn StackText(a0:int64, a1:int64, a2:int64, a3:int64, a4:int64, a5:int64, a6:int64, a7:int64, flag0:bool, text:borrow[string], flag1:bool) int64
{
	value = a0 + a1 + a2 + a3 + a4 + a5 + a6 + a7 + len(text)
	if flag0 { value += 1 }
	if flag1 { value += 1 }
	ret value
}
fn Mixed(a0:int64, a1:int64, a2:int64, a3:int64, a4:int64, a5:int64, a6:int64, a7:int64, b0:float64, b1:float64, b2:float64, b3:float64, b4:float64, b5:float64, b6:float64, b7:float64, b8:float64, flag0:bool, flag1:bool, last:int64, flag2:bool, b9:float64) float64
{
	value = float64(a0 + a1 + a2 + a3 + a4 + a5 + a6 + a7 + last) + b0 + b1 + b2 + b3 + b4 + b5 + b6 + b7 + b8 + b9
	if flag0 { value += 1.0 }
	if flag1 { value += 1.0 }
	if flag2 { value += 1.0 }
	ret value
}
fn unused() { channel = new(chan[chan[int64]], 1); free(channel) }
MEH
cat > "$tmp/library/support/offset.meh" <<'MEH'
@mod support
fn Offset(value:int64) int64 { ret value + 1 }
MEH
cat > "$tmp/library/native.c" <<'C'
#include <stdint.h>
int64_t staticNative(void) { return 42; }
C
cat > "$tmp/consumer.c" <<'C'
#include "first.h"
#include <stdio.h>
#include <string.h>
extern void retain_text(uint64_t) __asm__("_mehfn.strRetain");
extern void release_text(uint64_t) __asm__("_mehfn.strRelease");
extern int check_second(void);
static int check_channels(void)
{
	for (int i = 0; i < 10000; ++i) {
		meh_chan *value = first_makeChannel();
		if (!value || first_echoChannel(value) != value) return 90;
		first_channelTuple_result tuple = first_channelTuple(value);
		if (tuple.f0 != value || !tuple.f1 || tuple.f2 != 2.5) return 91;
		first_sendChannel(value, i);
		if (first_stackChannel(1, 2, 3, 4, 5, 6, 7, 8, true, value, false) != i + 36) return 92;
		first_sendChannel(value, -9);
		first_closeChannel(value);
		if (first_readChannel(value) != -9 || first_readChannel(value) != 0) return 93;
		first_dropChannel(value);
		value = first_makeFloatChannel();
		if (first_readFloatChannel(value) != 1.25) return 94;
		first_dropFloatChannel(value);
		value = first_makePairChannel();
		LibraryChannelPair pair = {i, i + 1};
		first_sendPairChannel(value, pair);
		first_sendPairChannel(value, pair);
		pair.left = -1;
		LibraryChannelPair received = first_readPairChannel(value);
		first_dropPairChannel(value);
		if (received.left != i || received.right != i + 1) return 95;
		int64_t before = first_handleCount();
		value = first_makeHandleChannel();
		void *handle = first_readHandleChannel(value);
		first_dropHandleChannel(value);
		if (!handle || first_handleValue(handle) != 11 || first_handleCount() != before + 1) return 96;
		meh_str *label = first_handleLabel(handle);
		first_dropHandle(handle);
		if (!label || label->refcount != 1 || label->length != 8 || memcmp(label->data, "handle 3", 8) || first_handleCount() != before + 2) return 97;
		release_text((uint64_t)(uintptr_t)label);
		value = first_makeSourceChannel();
		meh_interface source = first_readSourceChannel(value);
		first_dropSourceChannel(value);
		if (!source.data || first_sourceValue(source) != 13 || first_handleCount() != before + 3) return 98;
		first_dropSource(source);
		if (first_handleCount() != before + 4) return 99;
		value = first_makeNestedChannel();
		if (!value || first_readNestedChannel(value) != 41) return 101;
		first_dropNestedChannel(value);
		/* Free an undrained outer channel to check recursive cleanup. */
		first_dropNestedChannel(first_makeNestedChannel());
	}
	meh_chan *empty = first_emptyChannel();
	if (empty || first_echoChannel(empty)) return 100;
	first_dropChannel(empty);
	return 0;
}
static int check_buffers(void)
{
	for (int i = 0; i < 10000; ++i) {
		void *value = first_createBuffer(1);
		if (!value || first_bufferLength(value) != 0 || first_bufferCapacity(value) != 1 || first_echoBuffer(value) != value) return 80;
		first_appendBuffer(value, 511);
		first_appendBuffer(value, 66);
		if (first_bufferLength(value) != 2 || first_bufferCapacity(value) < 2) return 81;
		first_bufferPair_result pair = first_bufferPair(value);
		if (pair.f0 != value || pair.f1 != 2.5 || !pair.f2) return 82;
		first_bufferNine_result nine = first_bufferNine(value);
		if (nine.f0 != value || nine.f1 != 1 || nine.f2 != 2 || nine.f3 != 3 || nine.f4 != 4 || nine.f5 != 5 || nine.f6 != 6 || nine.f7 != 7 || nine.f8 != 8) return 83;
		if (first_stackBuffer(1, 2, 3, 4, 5, 6, 7, 8, true, value, false) != 38) return 84;
		meh_list *bytes = first_freezeBuffer(value);
		if (!bytes || bytes->length != 2 || ((uint8_t *)bytes->items)[0] != 255 || ((uint8_t *)bytes->items)[1] != 66 || first_bufferLength(value) != 0 || first_bufferCapacity(value) != 0) return 85;
		first_appendBuffer(value, 67);
		first_resetBuffer(value);
		if (first_bufferLength(value) != 0 || first_bufferCapacity(value) == 0 || ((uint8_t *)bytes->items)[0] != 255) return 86;
		first_dropBuffer(value);
		if (((uint8_t *)bytes->items)[1] != 66) return 87;
		first_dropBufferBytes(bytes);
	}
	void *empty = first_emptyBuffer();
	if (empty || first_bufferLength(empty) || first_bufferCapacity(empty) || first_echoBuffer(empty)) return 88;
	first_appendBuffer(empty, 1);
	first_resetBuffer(empty);
	first_dropBuffer(empty);
	return 0;
}
static int text_is(meh_str *text, const char *expected)
{
	return text && text->refcount == 1 && text->length == strlen(expected) && memcmp(text->data, expected, text->length) == 0;
}
static int check_managed(void)
{
	for (int i = 0; i < 10000; ++i) {
		meh_str *text = first_makeText();
		if (!text_is(text, "owned 7")) return 10;
		if (first_borrowText(text) != text || first_textLength(text) != 7 || text->refcount != 1) return 11;
		if (first_echoText(text) != text || !text_is(text, "owned 7")) return 12;
		retain_text((uint64_t)(uintptr_t)text);
		if (text->refcount != 2 || first_consumeLength(text) != 7 || text->refcount != 1) return 13;
		if (first_stackText(1, 2, 3, 4, 5, 6, 7, 8, true, text, false) != 44 || text->refcount != 1) return 14;
		first_borrowPair_result borrowed = first_borrowPair(text);
		if (borrowed.f0 != text || borrowed.f1 != text || text->refcount != 1) return 23;
		release_text((uint64_t)(uintptr_t)text);
		meh_str *problem = first_problem(false);
		if (!text_is(problem, "problem 7")) return 15;
		retain_text((uint64_t)(uintptr_t)problem);
		if (!first_errorPresent(problem) || problem->refcount != 1) return 15;
		if (first_borrowError(problem) != problem || problem->refcount != 1) return 16;
		retain_text((uint64_t)(uintptr_t)problem);
		meh_str *alias = first_echoError(problem);
		if (alias != problem || problem->refcount != 2) return 17;
		release_text((uint64_t)(uintptr_t)alias);
		if (problem->refcount != 1) return 18;
		retain_text((uint64_t)(uintptr_t)problem);
		retain_text((uint64_t)(uintptr_t)problem);
		if (first_errorFloat(problem, problem) != 3.25 || problem->refcount != 1) return 20;
		retain_text((uint64_t)(uintptr_t)problem);
		if (first_stackError(1, 2, 3, 4, 5, 6, 7, 8, true, problem, false) != 38 || problem->refcount != 1) return 21;
		retain_text((uint64_t)(uintptr_t)problem);
		first_consumeError(problem);
		if (problem->refcount != 1) return 22;
		retain_text((uint64_t)(uintptr_t)problem);
		first_errorTuple_result pair = first_errorTuple(problem);
		if (pair.f0 != 42 || pair.f1 != problem || problem->refcount != 2) return 24;
		release_text((uint64_t)(uintptr_t)pair.f1);
		if (problem->refcount != 1) return 24;
		release_text((uint64_t)(uintptr_t)problem);
		if (first_problem(true) || first_echoError(NULL) || first_borrowError(NULL) || first_errorPresent(NULL)) return 19;
	}
	return 0;
}
static int check_tuples(void)
{
	first_intPair_result ints = first_intPair();
	if (ints.f0 != 17 || ints.f1 != 23) return 30;
	first_floatPair_result floats = first_floatPair();
	if (floats.f0 != 1.25 || floats.f1 != 2.5) return 31;
	first_mixedPair_result mixed = first_mixedPair();
	if (mixed.f0 != 17 || mixed.f1 != 2.5) return 32;
	first_tupleRoundtrip_result roundtrip = first_tupleRoundtrip();
	if (roundtrip.f0 != 34 || roundtrip.f1 != 5.0) return 40;
	first_boolPair_result bools = first_boolPair();
	if (!bools.f0 || !bools.f1) return 33;
	first_floatFour_result four = first_floatFour();
	if (four.f0 != 1.25 || four.f1 != 2.5 || four.f2 != 3.75 || four.f3 != 4.5) return 34;
	first_floatFive_result five = first_floatFive();
	if (five.f0 != 1.25 || five.f1 != 2.5 || five.f2 != 3.75 || five.f3 != 4.5 || five.f4 != 5.25) return 35;
	first_nine_result nine = first_nine();
	if (nine.f0 != 1 || nine.f1 != 2 || nine.f2 != 3 || nine.f3 != 4 || nine.f4 != 5 || nine.f5 != 6 || nine.f6 != 7 || nine.f7 != 8 || nine.f8 != 9) return 36;
	first_nineBools_result small = first_nineBools();
	if (!small.f0 || small.f1 || !small.f2 || small.f3 || !small.f4 || small.f5 || !small.f6 || small.f7 || !small.f8) return 37;
	struct { first_largeBools_result value; unsigned char guard[8]; } large;
	memset(&large, 0x5a, sizeof(large));
	large.value = first_largeBools();
	if (!large.value.f0 || large.value.f1 || !large.value.f2 || large.value.f3 || !large.value.f4 || large.value.f5 || !large.value.f6 || large.value.f7 || !large.value.f8 || large.value.f9 || !large.value.f10 || large.value.f11 || !large.value.f12 || large.value.f13 || !large.value.f14 || large.value.f15 || !large.value.f16) return 38;
	for (unsigned i = 0; i < sizeof(large.guard); ++i) if (large.guard[i] != 0x5a) return 39;
	return 0;
}
static int check_handles(void)
{
	for (int i = 0; i < 10000; ++i) {
		int64_t before = first_handleCount();
		void *handle = first_createHandle(i);
		char expected[64];
		snprintf(expected, sizeof(expected), "handle %d", i);
		int64_t value = i + (int64_t)strlen(expected);
		if (!handle || first_borrowHandle(handle) != handle || first_handleCount() != before) return 50;
		if (first_handleValue(handle) != value || first_echoHandle(handle) != handle || first_handleCount() != before) return 51;
		first_handlePair_result pair = first_handlePair(handle);
		if (pair.f0 != handle || pair.f1 != handle) return 52;
		first_dropHandle(pair.f0);
		first_dropHandle(pair.f1);
		if (first_handleCount() != before || first_handleValue(handle) != value) return 53;
		if (first_stackHandle(1, 2, 3, 4, 5, 6, 7, 8, true, handle, false) != 37 + value || first_handleCount() != before) return 54;
		meh_str *label = first_handleLabel(handle);
		if (!label || label->refcount != 2) return 55;
		first_newHandlePair_result fresh = first_newHandlePair(7);
		if (!fresh.f0 || fresh.f1 != 2.5 || first_handleValue(fresh.f0) != 15) return 56;
		first_dropHandle(fresh.f0);
		if (first_handleCount() != before + 1) return 57;
		if (first_consumeHandle(handle) != value || first_handleCount() != before + 2 || !text_is(label, expected)) return 58;
		release_text((uint64_t)(uintptr_t)label);
	}
	first_dropHandle(NULL);
	first_handlePair_result nil_pair = first_handlePair(NULL);
	if (first_borrowHandle(NULL) || first_echoHandle(NULL) || nil_pair.f0 || nil_pair.f1) return 59;
	return first_handleCount() == 20000 ? 0 : 59;
}
static int check_collections(void)
{
	for (int i = 0; i < 10000; ++i) {
		int64_t before = first_handleCount();
		meh_list *list = first_makeHandleList();
		if (!list || list->refcount != 1 || list->length != 2 || first_borrowHandleList(list) != list || first_echoHandleList(list) != list) return 60;
		first_handleListPair_result lists = first_handleListPair(list);
		if (lists.f0 != list || lists.f1 != list || list->refcount != 3) return 61;
		first_dropHandleList(lists.f0);
		first_dropHandleList(lists.f1);
		if (list->refcount != 1 || first_handleCount() != before) return 62;
		void *item = first_handleListItem(list, 0);
		if (!item || first_consumeHandleList(list) != 2 || first_handleCount() != before + 1 || first_handleValue(item) != 9) return 63;
		first_dropHandle(item);
		if (first_handleCount() != before + 2) return 64;
		meh_map *map = first_makeHandleMap();
		if (!map || first_borrowHandleMap(map) != map || first_echoHandleMap(map) != map) return 65;
		first_handleMapPair_result maps = first_handleMapPair(map);
		if (maps.f0 != map || maps.f1 != 2.5) return 66;
		first_dropHandleMap(maps.f0);
		if (first_handleCount() != before + 2) return 67;
		item = first_handleMapItem(map, 1);
		if (!item || first_consumeHandleMap(map) != 2 || first_handleCount() != before + 3 || first_handleValue(item) != 11) return 68;
		first_dropHandle(item);
		if (first_handleCount() != before + 4) return 69;
		void *set = first_makeTextSet();
		meh_str *needle = first_makeText();
		if (!set || first_borrowTextSet(set) != set || first_echoTextSet(set) != set || !first_textSetContains(set, needle) || needle->refcount != 1) return 70;
		first_textSetPair_result sets = first_textSetPair(set);
		if (sets.f0 != set || sets.f1 != set) return 71;
		first_dropTextSet(sets.f0);
		first_dropTextSet(sets.f1);
		if (!first_textSetContains(set, needle)) return 72;
		meh_str *text = first_textSetFirst(set);
		if (!text || text->refcount != 2 || first_consumeTextSet(set) != 2) return 73;
		if (!text_is(text, "owned 7") && !text_is(text, "other 9")) return 74;
		release_text((uint64_t)(uintptr_t)text);
		release_text((uint64_t)(uintptr_t)needle);
	}
	return first_handleCount() == 60000 ? 0 : 75;
}
int main(void)
{
	if (first_add(20, 21) != 42) return 1;
	if (first_increment(2) != 7) return 2;
	first_reset();
	if (first_increment(1) != 6) return 3;
	if (!first_toggle(false) || first_toggle(true)) return 4;
	if (first_narrow(1.25) != 1.75 || first_nativeValue() != 42) return 5;
	if (first_mixed(1, 2, 3, 4, 5, 6, 7, 8, 1., 2., 3., 4., 5., 6., 7., 8., 9., true, false, 100, true, 10.) != 193.) return 6;
	if (check_second() != 0) return 7;
	if (first_increment(0) != 6) return 8;
	int managed_status = check_managed();
	if (managed_status) return managed_status;
	int tuple_status = check_tuples();
	if (tuple_status) return tuple_status;
	int handle_status = check_handles();
	if (handle_status) return handle_status;
	int collection_status = check_collections();
	if (collection_status) return collection_status;
	int buffer_status = check_buffers();
	if (buffer_status) return buffer_status;
	int channel_status = check_channels();
	if (channel_status) return channel_status;
	first_report();
	puts("static libraries ok");
	return 0;
}
C
cat > "$tmp/second.c" <<'C'
#include "second.h"
int check_second(void)
{
	if (second_add(20, 21) != 42) return 1;
	if (second_increment(0) != 5 || second_handleCount() != 0) return 2;
	void *handle = second_createHandle(9);
	if (!handle || second_handleValue(handle) != 17) return 3;
	second_dropHandle(handle);
	return second_handleCount() == 1 ? 0 : 4;
}
C
printf 'library runtime ok\nstatic libraries ok\n' > "$tmp/expected.stdout"
: > "$tmp/expected.stderr"
printf 'fn main() { println("runtime seed") }\n' > "$tmp/runtime/main.meh"
printf '#include "quoted-library.h"\nint main(void) { return quoted_library_add(20, 21) == 42 ? 0 : 1; }\n' > "$tmp/quoted.c"
cat > "$tmp/modes/exports.meh" <<'MEH'
@mod probe
@manual
fn Manual(value:int64) int64 { ret value + 1 }
@auto
fn Auto(value:int64) int64 { ret value + 2 }
MEH
printf '#include "modes.h"\nint main(void) { return modes_manual(40) == 41 && modes_auto(40) == 42 ? 0 : 1; }\n' > "$tmp/modes.c"
check_backend() (
	backend=$1
	# Build the source-matched runtime for C consumers of LLVM archives too.
	MEH_BACKEND= MEH_CACHE_DIR="$tmp/$backend-cache" gtimeout -k 5 90 "$mehc" build "$tmp/runtime/main.meh" -o "$tmp/$backend/runtime-seed" --stdlib "$stdlib" --static-runtime --static-stdlib --force > "$tmp/$backend/runtime.log" 2>&1 || { cat "$tmp/$backend/runtime.log" >&2; fail "$backend runtime seed failed"; }
	runtime=$(rg --files "$tmp/$backend-cache/runtime-static" | sed -n '/\/libmeh_runtime\.a$/p')
	[ -f "$runtime" ] || fail "$backend source runtime archive missing or ambiguous"
	for name in first second; do
		MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/$backend-cache" gtimeout -k 5 90 "$mehc" build "$tmp/library/exports.meh" -o "$tmp/$backend/lib$name.a" --stdlib "$stdlib" --static-runtime --static-stdlib --force --verbose > "$tmp/$backend/$name.log" 2>&1 || { cat "$tmp/$backend/$name.log" >&2; fail "$backend $name build failed"; }
		[ -s "$tmp/$backend/$name.h" ] || fail "$backend header missing"
		nm -gU "$tmp/$backend/lib$name.a" > "$tmp/$backend/$name.symbols" 2>&1
		grep -Fq "_${name}.Add" "$tmp/$backend/$name.symbols" || fail "$backend public symbol missing"
		if grep -Eq ' (_main|_helper|_var\.Counter)$' "$tmp/$backend/$name.symbols"; then fail "$backend leaked private symbols or process entry"; fi
		if [ "$backend" = darwin-arm64 ]; then
			if grep -Eq '(^|/)(llvm-mc|opt|llc)( |$)' "$tmp/$backend/$name.log"; then fail 'direct library invoked an LLVM code generator'; fi
		fi
	done
	MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/$backend-cache" gtimeout -k 5 90 "$mehc" build "$tmp/library/exports.meh" -o "$tmp/$backend/libfirst.a" --stdlib "$stdlib" --static-runtime --static-stdlib > "$tmp/$backend/cache.log" 2>&1 || { cat "$tmp/$backend/cache.log" >&2; fail "$backend cached build failed"; }
	grep -Fq 'up to date (cached)' "$tmp/$backend/cache.log" || fail "$backend archive cache missed"
	rm "$tmp/$backend/first.h"
	MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/$backend-cache" gtimeout -k 5 90 "$mehc" build "$tmp/library/exports.meh" -o "$tmp/$backend/libfirst.a" --stdlib "$stdlib" --static-runtime --static-stdlib > "$tmp/$backend/header.log" 2>&1 || { cat "$tmp/$backend/header.log" >&2; fail "$backend missing header rebuild failed"; }
	[ -s "$tmp/$backend/first.h" ] || fail "$backend missing header was not regenerated"
	gtimeout -k 2 20 clang -I"$tmp/$backend" "$tmp/consumer.c" "$tmp/second.c" "$tmp/$backend/libfirst.a" "$tmp/$backend/libsecond.a" -o "$tmp/$backend/consumer" > "$tmp/$backend/link.log" 2>&1 || { cat "$tmp/$backend/link.log" >&2; fail "$backend C consumer link failed"; }
	if gtimeout -k 2 10 "$tmp/$backend/consumer" > "$tmp/$backend/stdout" 2> "$tmp/$backend/stderr"; then :
	else
		rc=$?
		cat "$tmp/$backend/stdout" "$tmp/$backend/stderr" >&2
		fail "$backend C consumer failed (exit $rc)"
	fi
	cmp "$tmp/expected.stdout" "$tmp/$backend/stdout" || fail "$backend stdout differs"
	cmp "$tmp/expected.stderr" "$tmp/$backend/stderr" || fail "$backend stderr differs"
	MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/$backend-cache" gtimeout -k 5 90 "$mehc" build "$tmp/library/exports.meh" -o "$tmp/$backend/libquoted-library.a" --stdlib "$stdlib" --static-runtime --static-stdlib --force > "$tmp/$backend/quoted.log" 2>&1 || { cat "$tmp/$backend/quoted.log" >&2; fail "$backend hyphenated library build failed"; }
	gtimeout -k 2 20 clang -I"$tmp/$backend" "$tmp/quoted.c" "$tmp/$backend/libquoted-library.a" -o "$tmp/$backend/quoted" > "$tmp/$backend/quoted-link.log" 2>&1 || { cat "$tmp/$backend/quoted-link.log" >&2; fail "$backend hyphenated C consumer link failed"; }
	gtimeout -k 2 10 "$tmp/$backend/quoted" > "$tmp/$backend/quoted.stdout" 2> "$tmp/$backend/quoted.stderr" || fail "$backend hyphenated C consumer failed"
	[ ! -s "$tmp/$backend/quoted.stdout" ] && [ ! -s "$tmp/$backend/quoted.stderr" ] || fail "$backend hyphenated C consumer wrote unexpected output"
	# No globals: LLVM must retain explicit ownership roots during extraction too.
	MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/$backend-cache" gtimeout -k 5 90 "$mehc" build "$tmp/modes/exports.meh" -o "$tmp/$backend/libmodes.a" --stdlib "$stdlib" --static-runtime --static-stdlib --force > "$tmp/$backend/modes.log" 2>&1 || { cat "$tmp/$backend/modes.log" >&2; fail "$backend ownership export build failed"; }
	gtimeout -k 2 20 clang -I"$tmp/$backend" "$tmp/modes.c" "$tmp/$backend/libmodes.a" -o "$tmp/$backend/modes" > "$tmp/$backend/modes-link.log" 2>&1 || { cat "$tmp/$backend/modes-link.log" >&2; fail "$backend ownership export link failed"; }
	gtimeout -k 2 10 "$tmp/$backend/modes" > "$tmp/$backend/modes.stdout" 2> "$tmp/$backend/modes.stderr" || fail "$backend ownership export consumer failed"
	[ ! -s "$tmp/$backend/modes.stdout" ] && [ ! -s "$tmp/$backend/modes.stderr" ] || fail "$backend ownership export consumer wrote unexpected output"
)
if [ "$jobs" = 1 ]; then
	check_backend darwin-arm64
	check_backend llvm
else
	check_backend darwin-arm64 > "$tmp/direct-check.log" 2>&1 & direct_pid=$!
	check_backend llvm > "$tmp/llvm-check.log" 2>&1 & llvm_pid=$!
	failed=0
	wait "$direct_pid" || failed=1
	wait "$llvm_pid" || failed=1
	if [ "$failed" = 1 ]; then
		cat "$tmp/direct-check.log" "$tmp/llvm-check.log" >&2
		fail 'backend checks failed'
	fi
fi
for name in first second; do cmp "$tmp/llvm/$name.h" "$tmp/darwin-arm64/$name.h" || fail 'backend C headers differ'; done
cat > "$tmp/rejected/exports.meh" <<'MEH'
@mod rejected
struct Record { value:chan[chan[int64]] }
fn Unsupported(value:Record) int64 { ret 0 }
MEH
set +e
MEH_BACKEND= MEH_CACHE_DIR="$tmp/darwin-arm64-cache" gtimeout -k 5 60 "$mehc" build "$tmp/rejected/exports.meh" -o "$tmp/rejected/librejected.a" --stdlib "$stdlib" --force > "$tmp/rejected/build.log" 2>&1
rc=$?
set -e
[ "$rc" = 1 ] && [ ! -e "$tmp/rejected/librejected.a" ] && grep -Fq "library export 'Unsupported'" "$tmp/rejected/build.log" && grep -Fq "$tmp/rejected/exports.meh:3" "$tmp/rejected/build.log" || { cat "$tmp/rejected/build.log" >&2; fail 'unsupported export lacks a prompt source diagnostic'; }
printf 'static libraries: scalar/string/error/class/list/map/set/buffer/channel/void exports, nested-channel cleanup, C tuple returns, managed and explicit ownership, stack ABI, quoted names, imports, native/runtime dependencies, private symbols, cache and diagnostics pass\n'

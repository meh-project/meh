#!/bin/sh
set -eu
mehc=${1:?compiler executable required}
stdlib=${2:?standard library directory required}
case "$mehc" in /*) ;; *) mehc="$PWD/$mehc" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
[ "$(uname -s)" = Darwin ] && [ "$(uname -m)" = arm64 ] || exit 0
jobs=${MEH_LIBRARY_TEST_JOBS:-2}
case "$jobs" in 1|2) ;; *) printf 'MEH_LIBRARY_TEST_JOBS must be 1 or 2\n' >&2; exit 1 ;; esac
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-interface-library.XXXXXX")
trap 'wait; rm -rf "$tmp"' EXIT
trap 'exit 1' HUP INT TERM
mkdir -p "$tmp/library"
fail() { printf 'interface library ABI: %s\n' "$*" >&2; exit 1; }
cat > "$tmp/library/exports.meh" <<'MEH'
@mod probe
mut Deaths:int64
interface AbiLibrarySource { fn read() int64 }
class AbiLibraryProbe
{
	value:int64
	fn init(value:int64) { self.value = value }
	fn read() int64 { ret self.value }
	fn deinit() { Deaths += 1 }
}
fn Make(value:int64) AbiLibrarySource { ret new AbiLibraryProbe(value) }
fn Borrow(value:borrow[AbiLibrarySource]) borrow(value) AbiLibrarySource { ret value }
fn Echo(value:AbiLibrarySource) AbiLibrarySource { ret value }
fn Noop(value:borrow[AbiLibrarySource]) {}
fn Present(value:borrow[AbiLibrarySource]) bool { ret value != nil }
fn Float(value:borrow[AbiLibrarySource]) float64 { ret float64(value.read()) + 0.25 }
fn Use(value:AbiLibrarySource) int64 { ret value.read() }
fn Drop(value:take AbiLibrarySource) {}
fn Void(value:AbiLibrarySource) {}
fn Bool(value:AbiLibrarySource) bool { ret value != nil }
fn Count() int64 { ret Deaths }
fn MakeAny(value:int64) any { ret new AbiLibraryProbe(value) }
fn EchoAny(value:any) any { ret value }
fn ReadAny(value:borrow[any]) int64
{
	values = map[string]any{ "value":value }
	probe, found = values["value":AbiLibraryProbe]
	if !found { ret -1 }
	ret probe.read()
}
fn UseAny(value:any) int64 { ret ReadAny(value) }
fn MakeCallback(value:int64) fn (int64) int64
{
	probe = new AbiLibraryProbe(value)
	ret fn (extra:int64) int64 { ret probe.read() + extra }
}
fn BorrowCallback(value:borrow[fn (int64) int64]) borrow(value) fn (int64) int64 { ret value }
fn UseCallback(value:fn (int64) int64, extra:int64) int64 { ret value(extra) }
fn staticCallback(extra:int64) int64 { ret extra + 2 }
fn StaticCallback() fn (int64) int64 { ret staticCallback }
fn Split(value:borrow[AbiLibrarySource]) AbiLibrarySource, float64, int64 { ret value, 2.5, 42 }
fn Pair(value:borrow[AbiLibrarySource]) AbiLibrarySource, AbiLibrarySource { ret value, value }
fn Many(value:borrow[AbiLibrarySource]) AbiLibrarySource, AbiLibrarySource, AbiLibrarySource, AbiLibrarySource, AbiLibrarySource { ret value, value, value, value, value }
fn SevenTwo(a:int64, b:int64, c:int64, d:int64, e:int64, f:int64, g:int64, first:AbiLibrarySource, second:AbiLibrarySource, flag:bool) float64
{
	result = float64(a + b + c + d + e + f + g + first.read() + second.read()) + 0.25
	if flag { result += 1.0 }
	ret result
}
fn Six(a:int64, b:int64, c:int64, d:int64, e:int64, f:int64, value:borrow[AbiLibrarySource], flag:bool) int64
{
	result = a + b + c + d + e + f + value.read()
	if flag { result += 1 }
	ret result
}
fn Seven(a:int64, b:int64, c:int64, d:int64, e:int64, f:int64, g:int64, value:borrow[AbiLibrarySource], flag:bool) int64
{
	result = a + b + c + d + e + f + g + value.read()
	if flag { result += 1 }
	ret result
}
fn Eight(a:int64, b:int64, c:int64, d:int64, e:int64, f:int64, g:int64, h:int64, value:borrow[AbiLibrarySource], flag:bool) int64
{
	result = a + b + c + d + e + f + g + h + value.read()
	if flag { result += 1 }
	ret result
}
MEH
cat > "$tmp/consumer.c" <<'C'
#include "abi.h"
#include <stdio.h>
static int same(meh_interface left, meh_interface right)
{
	return left.data == right.data && left.itab == right.itab;
}
int main(void)
{
	for (int i = 0; i < 10000; ++i) {
		int64_t before = abi_count();
		meh_interface value = abi_make(i);
		if (!value.data || !value.itab || !same(abi_borrow(value), value)) return 1;
		abi_noop(value);
		if (!abi_present(value) || abi_float(value) != i + 0.25 || abi_count() != before) return 2;
		if (abi_six(1, 2, 3, 4, 5, 6, value, true) != i + 22) return 3;
		if (abi_seven(1, 2, 3, 4, 5, 6, 7, value, true) != i + 29) return 4;
		if (abi_eight(1, 2, 3, 4, 5, 6, 7, 8, value, true) != i + 37) return 5;
		abi_pair_result pair = abi_pair(value);
		if (!same(pair.f0, value) || !same(pair.f1, value)) return 12;
		if (abi_sevenTwo(1, 2, 3, 4, 5, 6, 7, pair.f0, pair.f1, true) != 2 * i + 29.25 || abi_count() != before) return 13;
		abi_many_result many = abi_many(value);
		if (!same(many.f0, value) || !same(many.f1, value) || !same(many.f2, value) || !same(many.f3, value) || !same(many.f4, value)) return 14;
		abi_drop(many.f0);
		abi_drop(many.f1);
		abi_drop(many.f2);
		abi_drop(many.f3);
		abi_drop(many.f4);
		if (abi_count() != before) return 15;
		abi_split_result split = abi_split(value);
		if (!same(split.f0, value) || split.f1 != 2.5 || split.f2 != 42) return 6;
		abi_drop(value);
		if (abi_count() != before || abi_float(split.f0) != i + 0.25) return 7;
		abi_drop(split.f0);
		if (abi_count() != before + 1) return 8;
		value = abi_make(i);
		meh_interface echo = abi_echo(value);
		if (!same(echo, value) || abi_use(echo) != i || abi_count() != before + 2) return 9;
		if (!abi_bool(abi_make(i)) || abi_count() != before + 3) return 16;
		abi_void(abi_make(i));
		if (abi_count() != before + 4) return 17;
		meh_interface boxed = abi_makeAny(i);
		if (!boxed.data || !boxed.itab || abi_readAny(boxed) != i || abi_count() != before + 4) return 18;
		meh_interface boxed_echo = abi_echoAny(boxed);
		if (!same(boxed_echo, boxed) || abi_useAny(boxed_echo) != i || abi_count() != before + 5) return 19;
		meh_interface callback = abi_makeCallback(i);
		if (!callback.data || !callback.itab || !same(abi_borrowCallback(callback), callback)) return 20;
		if (abi_useCallback(callback, 3) != i + 3 || abi_count() != before + 6) return 21;
		callback = abi_staticCallback();
		if (!callback.itab || abi_useCallback(callback, 3) != 5 || abi_count() != before + 6) return 22;
		meh_interface nil = {0};
		abi_noop(nil);
		abi_drop(nil);
		if (abi_present(nil) || !same(abi_borrow(nil), nil) || !same(abi_echo(nil), nil)) return 10;
	}
	if (abi_count() != 60000) return 11;
	puts("interface C ABI ok");
	return 0;
}
C
printf 'interface C ABI ok\n' > "$tmp/expected"
check_backend() (
	backend=$1
	mkdir -p "$tmp/$backend"
	MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/$backend-cache" gtimeout -k 5 90 "$mehc" build "$tmp/library/exports.meh" -o "$tmp/$backend/libabi.a" --stdlib "$stdlib" --static-runtime --static-stdlib --force --verbose > "$tmp/$backend/build.log" 2>&1 || { cat "$tmp/$backend/build.log" >&2; fail "$backend archive build failed"; }
	if [ "$backend" = darwin-arm64 ]; then
		MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/$backend-cache" gtimeout -k 5 90 "$mehc" build "$tmp/library/exports.meh" -o "$tmp/$backend/libabi.a" --stdlib "$stdlib" --static-runtime --static-stdlib --force --verbose > "$tmp/$backend/warm.log" 2>&1 || { cat "$tmp/$backend/warm.log" >&2; fail 'direct warm build failed'; }
		if grep -Eq '(^|/)(llvm-mc|opt|llc)( |$)' "$tmp/$backend/warm.log"; then fail 'warm direct library invoked an LLVM code generator'; fi
	fi
	gtimeout -k 2 20 clang -I"$tmp/$backend" "$tmp/consumer.c" "$tmp/$backend/libabi.a" -o "$tmp/$backend/consumer" > "$tmp/$backend/link.log" 2>&1 || { cat "$tmp/$backend/link.log" >&2; fail "$backend C consumer link failed"; }
	if gtimeout -k 2 10 "$tmp/$backend/consumer" > "$tmp/$backend/stdout" 2> "$tmp/$backend/stderr"; then :
	else
		rc=$?
		cat "$tmp/$backend/stdout" "$tmp/$backend/stderr" >&2
		fail "$backend C consumer failed (exit $rc)"
	fi
	cmp "$tmp/expected" "$tmp/$backend/stdout" || fail "$backend stdout differs"
	[ ! -s "$tmp/$backend/stderr" ] || { cat "$tmp/$backend/stderr" >&2; fail "$backend unexpected stderr"; }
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
cmp "$tmp/darwin-arm64/abi.h" "$tmp/llvm/abi.h" || fail 'backend headers differ'
printf 'interface library ABI: register/stack boundaries, scalar/void/tuple results, indirect buffers, ownership and nil match both backends\n'

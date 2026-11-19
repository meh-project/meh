#!/bin/sh
set -eu
mehc=${1:?compiler executable required}
stdlib=${2:?standard library directory required}
provider=${MEH_SHARED_BACKEND:-llvm}
case "$provider" in llvm|darwin-arm64) ;; *) printf 'unsupported shared backend: %s\n' "$provider" >&2; exit 1 ;; esac
case "$mehc" in /*) ;; *) mehc="$PWD/$mehc" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
[ "$(uname -s)" = Darwin ] && [ "$(uname -m)" = arm64 ] || exit 0
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-dynlib-arguments.XXXXXX")
trap 'wait; rm -rf "$tmp"' EXIT
trap 'exit 1' HUP INT TERM
fail() { printf 'dynlib arguments: %s\n' "$*" >&2; exit 1; }
mkdir -p "$tmp/library" "$tmp/consumer"
cat > "$tmp/library/mehkfile" <<'MEH'
@inc mehk
fn targets()
{
	p = mehk.Project("example.com/abi/dynargs")
	l = p.SharedLibrary("dynargs")
	l.Source("exports.meh")
	mehk.AddProject(p)
}
MEH
cat > "$tmp/library/exports.meh" <<'MEH'
@mod dynargs
mut Deaths:int64
interface ForeignSource
{
	fn read() int64
	fn combine(value:ForeignSource) int64
	fn packed(a:int64, b:int64, c:int64, d:int64, e:int64, f:int64, value:borrow[fn () int64], first:bool, last:bool, number:int64, tail:bool) int64
}
class ForeignProbe
{
	value:int64
	fn init(value:int64) { self.value = value }
	fn read() int64 { ret self.value }
	fn combine(value:ForeignSource) int64
	{
		if value == nil { ret self.value }
		ret self.value + value.read()
	}
	fn packed(a:int64, b:int64, c:int64, d:int64, e:int64, f:int64, value:borrow[fn () int64], first:bool, last:bool, number:int64, tail:bool) int64
	{
		if !first or last or !tail { ret -1 }
		ret self.value + a + b + c + d + e + f + value() + number
	}
	fn deinit() { Deaths += 1 }
}
struct ForeignRecord { code:int64; flag:bool }
fn Make(value:int64) ForeignSource { ret new ForeignProbe(value) }
fn Count() int64 { ret Deaths }
fn packedValue() int64 { ret 8 }
fn Observe(value:borrow[ForeignSource]) int64 { ret value.read() + value.read() }
fn Inspect(value:borrow[ForeignSource]) int64 { ret value.packed(1, 2, 3, 4, 5, 6, packedValue, true, false, 64, true) + value.combine(value) }
fn Own(value:ForeignSource) int64, bool, float64 { ret value.read(), true, 2.5 }
fn Problem() error { ret error("shared " + int64(7).str()) }
fn HoldError(value:borrow[error]) error { ret value }
fn TakeError(value:take error) int64
{
	if value == nil { ret 0 }
	ret len(value.str())
}
fn ErrorValue(value:error) int64, bool, float64
{
	if value == nil { ret 0, false, 0.0 }
	ret len(value.str()), true, 3.5
}
fn Six(a:int64, b:int64, c:int64, d:int64, e:int64, f:int64, value:borrow[ForeignSource], first:bool, last:bool) int64
{
	result = a + b + c + d + e + f
	if value != nil { result += value.read() }
	if first { result += 100 }
	if last { result += 1000 }
	ret result
}
fn Seven(a:int64, b:int64, c:int64, d:int64, e:int64, f:int64, g:int64, value:borrow[ForeignSource], first:bool, last:bool) int64
{
	ret Six(a, b, c, d, e, f, value, first, last) + g
}
fn Two(a:int64, b:int64, c:int64, d:int64, e:int64, f:int64, g:int64, h:int64, left:borrow[ForeignSource], right:borrow[ForeignSource], first:bool, last:bool) int64
{
	ret Seven(a, b, c, d, e, f, g, left, first, last) + h + right.read()
}
fn Mixed(a:int64, b:int64, c:int64, d:int64, e:int64, f:int64, g:int64, h:int64, p:float64, q:float64, r:float64, s:float64, t:float64, u:float64, v:float64, w:float64, x:float64, first:bool, last:bool, number:int64, tail:bool) int64, bool, float64
{
	result = a + b + c + d + e + f + g + h + number
	if first { result += 100 }
	if last { result += 1000 }
	if tail { result += 10000 }
	ret result, first and !last and tail, p + q + r + s + t + u + v + w + x
}
fn Record(a:int64, b:int64, c:int64, d:int64, e:int64, f:int64, g:int64, h:int64, first:bool, last:bool, value:ForeignRecord, tail:bool) int64
{
	result = a + b + c + d + e + f + g + h + value.code
	if first and !last and value.flag and tail { result += 100 }
	ret result
}
MEH
MEH_BACKEND="${provider#darwin-arm64}" MEH_CACHE_DIR="$tmp/library-cache" gtimeout -k 5 150 "$mehc" build "$tmp/library" -o "$tmp/library/libdynargs.dylib" --stdlib "$stdlib" --runtime full --static-stdlib --force > "$tmp/library/build.log" 2>&1 || { cat "$tmp/library/build.log" >&2; fail "$provider provider build failed"; }
# If the library build generated the diagnostic runtime, use it for both consumers.
runtime=$(find "$tmp/library-cache" -name libmeh_runtime_full.dylib -type f -print 2>/dev/null | head -1)
if [ -n "$runtime" ]; then export DYLD_LIBRARY_PATH="$(dirname "$runtime")"; fi
cat > "$tmp/ownership.c" <<'C'
#include <dlfcn.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

static void *symbol(void *library, const char *name)
{
	void *address = dlsym(library, name);
	if (!address) { fprintf(stderr, "%s: %s\n", name, dlerror()); exit(1); }
	return address;
}

int main(int argc, char **argv)
{
	if (argc != 2) return 1;
	__asm__ volatile("mov x28, xzr" ::: "x28");
	// Unused scheduler hooks are supplied by a Meh host executable.
	void *library = dlopen(argv[1], RTLD_LAZY | RTLD_LOCAL);
	if (!library) { fprintf(stderr, "%s\n", dlerror()); return 1; }
	uintptr_t (*make)(void) = symbol(library, "meh.abi.9.dynargs.Problem");
	uintptr_t (*hold)(uintptr_t) = symbol(library, "meh.abi.9.dynargs.HoldError");
	int64_t (*take)(uintptr_t) = symbol(library, "meh.abi.9.dynargs.TakeError");
	if (take(0) != 0) return 1;
	for (int i = 0; i < 100; ++i) {
		uintptr_t error = make();
		if (hold(error) != error || *(uint32_t *)error != 2) {
			fprintf(stderr, "borrowed error return did not retain its source\n");
			return 1;
		}
		if (take(error) != 8 || *(uint32_t *)error != 1) {
			fprintf(stderr, "take error did not consume exactly one reference (remaining %u)\n", *(uint32_t *)error);
			return 1;
		}
		if (take(error) != 8) return 1;
	}
	return 0;
}
C
xcrun clang -Wall -Wextra -Werror "$tmp/ownership.c" -o "$tmp/ownership" || fail 'ownership oracle build failed'
"$tmp/ownership" "$tmp/library/libdynargs.dylib" || fail "$provider take-error ownership differs"
cat > "$tmp/consumer/main.meh" <<'MEH'
@dynlib "../library/libdynargs.dylib"
interface ForeignSource
{
	fn read() int64
	fn combine(value:ForeignSource) int64
	fn packed(a:int64, b:int64, c:int64, d:int64, e:int64, f:int64, value:borrow[fn () int64], first:bool, last:bool, number:int64, tail:bool) int64
}
struct ForeignRecord { code:int64; flag:bool }
extern fn Make(value:int64) ForeignSource
extern fn Count() int64
extern fn Observe(value:borrow[ForeignSource]) int64
extern fn Inspect(value:borrow[ForeignSource]) int64
extern fn Own(value:ForeignSource) int64, bool, float64
extern fn Problem() error
extern fn ErrorValue(value:error) int64, bool, float64
extern fn Six(a:int64, b:int64, c:int64, d:int64, e:int64, f:int64, value:borrow[ForeignSource], first:bool, last:bool) int64
extern fn Seven(a:int64, b:int64, c:int64, d:int64, e:int64, f:int64, g:int64, value:borrow[ForeignSource], first:bool, last:bool) int64
extern fn Two(a:int64, b:int64, c:int64, d:int64, e:int64, f:int64, g:int64, h:int64, left:borrow[ForeignSource], right:borrow[ForeignSource], first:bool, last:bool) int64
extern fn Mixed(a:int64, b:int64, c:int64, d:int64, e:int64, f:int64, g:int64, h:int64, p:float64, q:float64, r:float64, s:float64, t:float64, u:float64, v:float64, w:float64, x:float64, first:bool, last:bool, number:int64, tail:bool) int64, bool, float64
extern fn Record(a:int64, b:int64, c:int64, d:int64, e:int64, f:int64, g:int64, h:int64, first:bool, last:bool, value:ForeignRecord, tail:bool) int64
mut Trace:int64
mut ClientDeaths:int64
class ClientProbe
{
	value:int64
	fn init(value:int64) { self.value = value }
	fn read() int64 { ret self.value }
	fn combine(value:ForeignSource) int64
	{
		if value == nil { ret self.value }
		ret self.value + value.read()
	}
	fn packed(a:int64, b:int64, c:int64, d:int64, e:int64, f:int64, value:borrow[fn () int64], first:bool, last:bool, number:int64, tail:bool) int64
	{
		if !first or last or !tail { ret -1 }
		ret self.value + a + b + c + d + e + f + value() + number
	}
	fn deinit() { ClientDeaths += 1 }
}
fn next() int64 { Trace += 1; ret Trace }
fn packedValue() int64 { ret 8 }
fn main() int64
{
	for i = 0; i < 10000; i += 1
	{
		source = Make(42)
		other = Make(8)
		if source.read() != 42 or other.read() != 8 { ret 13 }
		if source.combine(other) != 50 or source.combine(nil) != 42 or other.read() != 8 { ret 18 }
		if source.packed(1, 2, 3, 4, 5, 6, packedValue, true, false, 64, true) != 135 { ret 16 }
		local:ForeignSource = new ClientProbe(17)
		if Observe(local) != 34 or ClientDeaths != i { ret 14 }
		if Inspect(local) != 144 or ClientDeaths != i { ret 17 }
		local = nil
		if ClientDeaths != i + 1 { ret 15 }
		owned, ownedFlag, ownedFloat = Own(source)
		if owned != 42 or !ownedFlag or ownedFloat != 2.5 { ret 8 }
		owned, ownedFlag, ownedFloat = Own(Make(12))
		if owned != 12 or !ownedFlag or ownedFloat != 2.5 { ret 9 }
		problem = Problem()
		errorValue, errorFlag, errorFloat = ErrorValue(problem)
		if errorValue != 8 or !errorFlag or errorFloat != 3.5 or problem.str() != "shared 7" { ret 10 }
		errorValue, errorFlag, errorFloat = ErrorValue(Problem())
		if errorValue != 8 or !errorFlag or errorFloat != 3.5 { ret 11 }
		errorValue, errorFlag, errorFloat = ErrorValue(nil)
		if errorValue != 0 or errorFlag or errorFloat != 0.0 { ret 12 }
		if Six(1, 2, 3, 4, 5, 6, source, false, true) != 1063 { ret 1 }
		Trace = 0
		if Seven(next(), next(), next(), next(), next(), next(), next(), source, true, false) != 170 or Trace != 7 { ret 2 }
		if Seven(1, 2, 3, 4, 5, 6, 7, nil, false, true) != 1028 { ret 3 }
		if Two(1, 2, 3, 4, 5, 6, 7, 8, source, other, true, false) != 186 { ret 4 }
		value, flag, floating = Mixed(1, 2, 3, 4, 5, 6, 7, 8, 1.0, 2.0, 3.0, 4.0, 5.0, 6.0, 7.0, 8.0, 9.0, true, false, 10, true)
		if value != 10146 or !flag or floating != 45.0 { ret 5 }
		if Record(1, 2, 3, 4, 5, 6, 7, 8, true, false, new ForeignRecord{code:42, flag:true}, true) != 178 { ret 6 }
		source = nil
		other = nil
		if Count() != 3 * i + 3 { ret 7 }
	}
	println("dynlib arguments ok")
	eprintln("dynlib stderr ok")
	ret 0
}
MEH
printf 'dynlib arguments ok\n' > "$tmp/expected.stdout"
printf 'dynlib stderr ok\n' > "$tmp/expected.stderr"
check_backend() (
	backend=$1
	mkdir -p "$tmp/$backend"
	MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/$backend-cache" gtimeout -k 5 90 "$mehc" build "$tmp/consumer/main.meh" -o "$tmp/$backend/consumer" --stdlib "$stdlib" --runtime full --static-stdlib --force --verbose > "$tmp/$backend/build.log" 2>&1 || { cat "$tmp/$backend/build.log" >&2; fail "$backend consumer build failed"; }
	if [ "$backend" = darwin-arm64 ]; then
		MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/$backend-cache" gtimeout -k 5 90 "$mehc" build "$tmp/consumer/main.meh" -o "$tmp/$backend/consumer" --stdlib "$stdlib" --runtime full --static-stdlib --force --verbose > "$tmp/$backend/warm.log" 2>&1 || { cat "$tmp/$backend/warm.log" >&2; fail 'direct warm build failed'; }
		if grep -Eq '(^|/)(llvm-mc|opt|llc)( |$)' "$tmp/$backend/warm.log"; then fail 'warm direct build invoked an LLVM code generator'; fi
	fi
	if gtimeout -k 2 20 "$tmp/$backend/consumer" > "$tmp/$backend/stdout" 2> "$tmp/$backend/stderr"; then :
	else rc=$?; cat "$tmp/$backend/stdout" "$tmp/$backend/stderr" >&2; fail "$backend consumer failed (exit $rc)"; fi
	cmp "$tmp/expected.stdout" "$tmp/$backend/stdout" || fail "$backend stdout differs"
	cmp "$tmp/expected.stderr" "$tmp/$backend/stderr" || fail "$backend stderr differs"
)
check_backend darwin-arm64 > "$tmp/direct-check.log" 2>&1 & direct_pid=$!
check_backend llvm > "$tmp/llvm-check.log" 2>&1 & llvm_pid=$!
failed=0
wait "$direct_pid" || failed=1
wait "$llvm_pid" || failed=1
if [ "$failed" = 1 ]; then cat "$tmp/direct-check.log" "$tmp/llvm-check.log" >&2; fail 'backend checks failed'; fi
printf 'dynlib arguments: interface register splits, packed stack booleans, mixed register exhaustion, nested calls, records, nil values, owned interface/error arguments, take-error reference counts, callbacks in both directions, dependency linking and 40,000 exact class destructions match LLVM\n'

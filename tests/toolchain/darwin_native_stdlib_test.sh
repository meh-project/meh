#!/bin/sh
set -eu
compiler=${1:?usage: darwin_native_stdlib_test.sh COMPILER STDLIB}
stdlib=${2:?usage: darwin_native_stdlib_test.sh COMPILER STDLIB}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
[ "$(uname -s):$(uname -m)" = Darwin:arm64 ] || exit 0
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp/meh-build}/meh-native-stdlib.XXXXXX")
cleanup() {
	result=$?
	if [ "$result" = 0 ]; then rm -rf "$tmp"; else printf 'Native standard-library artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
fail() { printf 'native standard library: %s\n' "$*" >&2; exit 1; }
timeout=$(command -v gtimeout || command -v timeout || true)
[ -n "$timeout" ] || fail 'gtimeout or timeout is required'
# A compiler project builds the full shared RT/Std pair automatically, rather
# than finding an installed pair or embedding the small imported subset.
mkdir "$tmp/mehc"
ln -s "$stdlib" "$tmp/stdlib"
cat > "$tmp/mehc/mehkfile" <<'MEH'
@inc mehk
fn targets()
{
	p = mehk.Project("example.com/native/stdlib")
	b = p.Binary("probe")
	b.Source("main.meh")
	mehk.AddProject(p)
}
MEH
cat > "$tmp/mehc/main.meh" <<'MEH'
@inc io
@inc os
mut deaths:int64
class OnceReader
{
	pos:int64
	fn read(buf:[]byte) int64, error
	{
		if self.pos != 0 { ret 0, nil }
		self.pos = 1
		buf[0] = byte(120)
		ret 1, nil
	}
	fn deinit() { deaths += 1 }
}
fn main() int64
{
	value, present = os.Getenv("MEH_NATIVE_STD_CHECK")
	if !present or value != "present" { ret 3 }
	reader:io.Reader = new OnceReader
	text, problem = io.ReadAll(reader)
	if text != "x" or problem != nil or deaths != 0 { ret 1 }
	reader = nil
	if deaths != 1 { ret 2 }
	println("native standard library ok")
	ret 0
}
MEH
printf 'native standard library ok\n' > "$tmp/probe.expected"
printf 'stdlib ownership ABI ok\n' > "$tmp/abi.expected"
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/leak.expected"
for phase in cold warm; do
	if ! MEH_BACKEND= MEH_CACHE_DIR="$tmp/cache" "$timeout" -k 5 240 "$compiler" build "$tmp/mehc" \
		--stdlib "$stdlib" --runtime full --strip never --verbose > "$tmp/$phase.log" 2>&1; then
		cat "$tmp/$phase.log" >&2; fail "$phase full standard-library build failed"
	fi
	if grep -Eq '(^|/)(llvm-mc|opt|llc)( |$)' "$tmp/$phase.log"; then fail "$phase build invoked an LLVM code generator"; fi
	if [ "$phase" = warm ]; then
		grep -Fq 'libmeh_runtime_full.dylib: up to date (cached)' "$tmp/$phase.log" || fail 'runtime cache was not reused'
		grep -Fq 'libmeh_std_full.dylib: up to date (cached)' "$tmp/$phase.log" || fail 'standard-library cache was not reused'
	fi
done
provider_dir="$tmp/mehc/darwin-arm64/full"
runtime="$provider_dir/libmeh_runtime_full.dylib"
library="$provider_dir/libmeh_std_full.dylib"
probe="$tmp/mehc/probe"
[ -f "$runtime" ] && [ -f "$library" ] || fail 'full shared library pair missing'
# Precompiled clients can import this helper from the ordered TimSort path.
/usr/bin/nm -gjU "$library" > "$tmp/exports"
grep -Fxq '_mehfn.sort.orderedMinRun' "$tmp/exports" || fail 'standard-library provider is missing the ordered TimSort helper'
/usr/bin/nm -u "$probe" > "$tmp/imports"
for symbol in mehfn.io.ReadAll mehfn.os.Getenv; do
	grep -Fq "_$symbol" "$tmp/imports" || fail "executable embedded $symbol instead of importing it"
done
if ! MEH_NATIVE_STD_CHECK=present MEH_LEAK=1 "$timeout" -k 5 30 "$probe" > "$tmp/probe.stdout" 2> "$tmp/probe.stderr"; then
	cat "$tmp/probe.stdout" "$tmp/probe.stderr" >&2; fail 'shared interface/environment execution failed'
fi
cmp "$tmp/probe.expected" "$tmp/probe.stdout"
cmp "$tmp/leak.expected" "$tmp/probe.stderr"
for lifetime in coroutine_defer_lifetimes coroutine_multi_return_lifetimes coroutine_constructor_lifetimes coroutine_capture_lifetimes coroutine_identity_lifetimes coroutine_string_operand_lifetimes coroutine_any_map_read_lifetimes coroutine_map_read_lifetimes coroutine_nested_read_lifetimes coroutine_format_lifetimes coroutine_template_lifetimes coroutine_scalar_union_lifetimes coroutine_syntax_list_lifetimes coroutine_affine_buffer_lifetimes coroutine_callable_list_lifetimes coroutine_global_lifetimes coroutine_byte_string_lifetimes coroutine_record_list_lifetimes coroutine_buffer_field_lifetimes coroutine_string_range_lifetimes coroutine_computed_mutation coroutine_literal_record_lifetimes coroutine_field_conversion_lifetimes coroutine_append_lifetimes coroutine_weak_field_lifetimes coroutine_list_slice_lifetimes coroutine_record_owner_store coroutine_nested_owner_lifetimes coroutine_discard_lifetimes coroutine_map_presence_lifetimes; do
	if ! MEH_BACKEND= MEH_CACHE_DIR="$tmp/cache" "$compiler" build \
		"$root/tests/toolchain/fixtures/$lifetime/main.meh" --stdlib "$stdlib" \
		--runtime full --static-stdlib --static-runtime --strip never -o "$tmp/$lifetime" > "$tmp/$lifetime.log" 2>&1; then
		cat "$tmp/$lifetime.log" >&2; fail "$lifetime did not compile"
	fi
	if ! MEH_LEAK=1 MEHPROCS=4 "$timeout" -k 5 30 "$tmp/$lifetime" > "$tmp/$lifetime.stdout" 2> "$tmp/$lifetime.stderr"; then
		cat "$tmp/$lifetime.stdout" "$tmp/$lifetime.stderr" >&2; fail "$lifetime failed"
	fi
	grep -Fxq 'workers 4' "$tmp/$lifetime.stdout"
	if [ "$lifetime" = coroutine_format_lifetimes ]; then grep -Fxq '41 -> 7 #17' "$tmp/$lifetime.stdout"; fi
	cmp "$tmp/leak.expected" "$tmp/$lifetime.stderr"
done
clang=$(xcrun --find clang)
sdk=$(xcrun --sdk macosx --show-sdk-path)
if ! "$clang" -isysroot "$sdk" "$root/tests/toolchain/fixtures/native_stdlib_abi/consumer.c" -o "$tmp/abi" > "$tmp/abi.link.log" 2>&1; then
	cat "$tmp/abi.link.log" >&2; fail 'independent C ABI consumer did not compile'
fi
if ! "$timeout" -k 5 30 "$tmp/abi" "$runtime" "$library" methods > "$tmp/abi.stdout" 2> "$tmp/abi.stderr"; then
	cat "$tmp/abi.stdout" "$tmp/abi.stderr" >&2; fail 'shared ownership ABI execution failed'
fi
cmp "$tmp/abi.expected" "$tmp/abi.stdout"
cmp "$tmp/leak.expected" "$tmp/abi.stderr"
if ! "$clang" -isysroot "$sdk" -dynamiclib "$root/tests/toolchain/fixtures/native_stdlib_abi/environment.c" \
	-L"$provider_dir" -lmeh_runtime_full -Wl,-rpath,"$provider_dir" -o "$tmp/environment.dylib" \
	> "$tmp/environment.link.log" 2>&1; then
	cat "$tmp/environment.link.log" >&2; fail 'runtime state constructor did not compile'
fi
printf 'shared interface cancellation ok\n' > "$tmp/cancellation.expected"
printf 'shared runtime state preserved\n' > "$tmp/environment.expected"
# Consumers use ordinary declarative projects so both backends use the same
# native pair, rather than generating another pair or embedding Std locally.
for backend in darwin-arm64 llvm; do
	for scenario in probe cancellation environment; do
		consumer="$tmp/$backend-$scenario"
		mkdir "$consumer"
		cp "$tmp/mehc/mehkfile" "$consumer/mehkfile"
		if [ "$scenario" = probe ]; then
			cp "$tmp/mehc/main.meh" "$consumer/main.meh"
		else
			cp "$root/tests/toolchain/fixtures/native_stdlib_abi/$scenario.meh" "$consumer/main.meh"
		fi
		if ! MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/$backend-cache" \
			DYLD_LIBRARY_PATH="$provider_dir" LIBRARY_PATH="$provider_dir" \
			"$timeout" -k 5 90 "$compiler" build "$consumer" --stdlib "$stdlib" --runtime full \
			--strip never --verbose > "$consumer/build.log" 2>&1; then
			cat "$consumer/build.log" >&2; fail "$backend $scenario build failed"
		fi
		if [ "$backend" = llvm ]; then
			grep -Eq '/llc( |$)' "$consumer/build.log" || fail "explicit LLVM $scenario selection was not honoured"
		elif grep -Eq '/(opt|llc)( |$)' "$consumer/build.log"; then
			fail "native $scenario build invoked opt or llc"
		fi
		/usr/bin/nm -u "$consumer/probe" > "$consumer/imports"
		injected=""
		leak=1
		expected_stderr="$tmp/leak.expected"
		if [ "$scenario" = environment ]; then
			grep -Fq '_var.runtimeEnvOverrides' "$consumer/imports" || fail "$backend executable did not import runtime state"
			injected="$tmp/environment.dylib"
			leak=0
			expected_stderr=/dev/null
		else
			grep -Fq '_mehfn.io.ReadAll' "$consumer/imports" || fail "$backend $scenario executable embedded io.ReadAll"
		fi
		if [ "$scenario" = probe ]; then
			grep -Fq '_mehfn.os.Getenv' "$consumer/imports" || fail "$backend executable embedded os.Getenv"
		fi
		if ! MEH_NATIVE_STD_CHECK=present MEH_LEAK="$leak" MEHPROCS=1 DYLD_LIBRARY_PATH="$provider_dir" \
			DYLD_INSERT_LIBRARIES="$injected" \
			"$timeout" -k 5 30 "$consumer/probe" > "$consumer/stdout" 2> "$consumer/stderr"; then
			cat "$consumer/stdout" "$consumer/stderr" >&2; fail "$backend $scenario execution failed"
		fi
		cmp "$tmp/$scenario.expected" "$consumer/stdout"
		cmp "$expected_stderr" "$consumer/stderr"
	done
done
# Mach-O interposition changes only an ABI result: failures must come from the
# generated startup checks, not from missing exports in a mock library.
while IFS='|' read -r symbol diagnostic; do
	if ! "$clang" -isysroot "$sdk" -dynamiclib "-DABI_SYMBOL=\"_$symbol\"" \
		"$root/tests/toolchain/fixtures/native_stdlib_abi/incompatible.c" \
		-L"$provider_dir" -lmeh_runtime_full -lmeh_std_full -Wl,-rpath,"$provider_dir" \
		-o "$tmp/incompatible.dylib" > "$tmp/incompatible.link.log" 2>&1; then
		cat "$tmp/incompatible.link.log" >&2; fail "$symbol interposer did not compile"
	fi
	if (MEH_NATIVE_STD_CHECK=present DYLD_INSERT_LIBRARIES="$tmp/incompatible.dylib" "$timeout" -k 5 30 "$probe" \
		> "$tmp/incompatible.stdout" 2> "$tmp/incompatible.stderr") 2>/dev/null; then
		fail "accepted incompatible $symbol"
	fi
	grep -Fq "$diagnostic" "$tmp/incompatible.stderr" || { cat "$tmp/incompatible.stderr" >&2; fail "$symbol rejection diagnostic missing"; }
	[ ! -s "$tmp/incompatible.stdout" ] || fail "$symbol rejection reached user main"
done <<'ABI'
mehfn.MehRuntimeABI|incompatible Meh runtime ABI
mehfn.MehCompilerABI|incompatible Meh shared ABI in runtime
meh_std.MehStdABI|incompatible Meh standard-library ABI
ABI
printf 'Native standard library: full shared build/cache, native/LLVM imports, environment/state preservation, interface ownership/cancellation, C ABI and startup rejection passed\n'

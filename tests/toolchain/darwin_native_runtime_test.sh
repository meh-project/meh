#!/bin/sh
set -eu
compiler=${1:?usage: darwin_native_runtime_test.sh COMPILER STDLIB}
stdlib=${2:?usage: darwin_native_runtime_test.sh COMPILER STDLIB}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
[ "$(uname -s):$(uname -m)" = Darwin:arm64 ] || exit 0
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
tmp=$(mktemp -d /tmp/meh-native-runtime.XXXXXX)
cleanup() {
	status=$?
	if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Native runtime artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
fail() { printf 'native runtime: %s\n' "$*" >&2; exit 1; }
mkdir "$tmp/source"
cat > "$tmp/program.meh" <<'MEH'
fn child() {}
fn main()
{
	if userPolicy() { exit(2) }
	task = co child()
	wait(task)
	println("native runtime policy ok")
}
MEH
printf 'native runtime policy ok\n' > "$tmp/policy.expected"
printf 'runtime private ABI ok\n' > "$tmp/abi.expected"
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/leak.expected"
clang=$(xcrun --find clang)
sdk=$(xcrun --sdk macosx --show-sdk-path)
for backend in llvm darwin-arm64; do
	cache="$tmp/$backend-cache"
	if [ "$backend" = darwin-arm64 ]; then
		cat > "$tmp/source/main.meh" <<'MEH'
const runtimeDiagnosticsEnabled:bool = false
const coroFixedWorkerTotal:int64 = 7
const coroRaceEnabled:bool = false
fn userPolicy() bool { ret runtimeDiagnosticsEnabled or coroRaceEnabled or coroFixedWorkerTotal != 7 }
MEH
	else
		printf 'fn userPolicy() bool { ret false }\n' > "$tmp/source/main.meh"
	fi
	cat "$tmp/program.meh" >> "$tmp/source/main.meh"
	if ! MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$cache" "$compiler" build "$tmp/source/main.meh" \
		--stdlib "$stdlib" --runtime full --workers 4 --static-runtime --static-stdlib --strip never --verbose \
		-o "$tmp/$backend" --force > "$tmp/$backend.build.log" 2>&1; then
		cat "$tmp/$backend.build.log" >&2; fail "$backend build failed"
	fi
	if [ "$backend" = darwin-arm64 ]; then
		if grep -Eq '(^|/)(llvm-mc|opt|llc)( |$)' "$tmp/$backend.build.log"; then fail 'native runtime invoked an LLVM code generator'; fi
		if ! MEH_BACKEND= MEH_CACHE_DIR="$cache" "$compiler" build "$tmp/source/main.meh" \
			--stdlib "$stdlib" --runtime full --workers 4 --static-runtime --static-stdlib --strip never --verbose \
			-o "$tmp/$backend" --force > "$tmp/warm.log" 2>&1; then
			cat "$tmp/warm.log" >&2; fail 'native warm build failed'
		fi
		grep -Fq 'libmeh_runtime.a: up to date (cached)' "$tmp/warm.log" || fail 'native runtime cache was not reused'
		if grep -Eq '(^|/)(llvm-mc|opt|llc)( |$)' "$tmp/warm.log"; then fail 'native warm runtime invoked an LLVM code generator'; fi
	else
		grep -Eq '/llc( |$)' "$tmp/$backend.build.log" || fail 'explicit LLVM selection was not honoured'
	fi
	for workers in absent 4; do
		if [ "$workers" = absent ]; then unset MEHPROCS; else export MEHPROCS=4; fi
		if ! MEH_LEAK=1 "$tmp/$backend" > "$tmp/policy.stdout" 2> "$tmp/policy.stderr"; then
			cat "$tmp/policy.stdout" "$tmp/policy.stderr" >&2; fail "$backend policy execution failed"
		fi
		cmp "$tmp/policy.expected" "$tmp/policy.stdout"
		cmp "$tmp/leak.expected" "$tmp/policy.stderr"
	done
	if MEHPROCS=3 "$tmp/$backend" > "$tmp/conflict.stdout" 2> "$tmp/conflict.stderr"; then fail "$backend accepted conflicting worker count"; fi
	grep -q 'conflicts with fixed --workers=4' "$tmp/conflict.stderr" || fail "$backend conflict diagnostic missing"
	unset MEHPROCS
	# LLVM embeds runtime code in executables. Request an archive consumer to
	# exercise its separate static runtime provider as the native control.
	if [ "$backend" = llvm ]; then
		printf 'fn Probe() int64 { ret 1 }\n' > "$tmp/source/exports.meh"
		if ! MEH_BACKEND=llvm MEH_CACHE_DIR="$cache" "$compiler" build "$tmp/source/exports.meh" \
			--stdlib "$stdlib" --runtime full --workers 4 --static-runtime --static-stdlib --strip never \
			-o "$tmp/libprobe.a" --force > "$tmp/llvm.archive.log" 2>&1; then
			cat "$tmp/llvm.archive.log" >&2; fail 'LLVM runtime archive build failed'
		fi
		rm "$tmp/source/exports.meh"
	fi
	archive=$(find "$cache/runtime-static" -name libmeh_runtime.a -type f)
	[ -f "$archive" ] || fail "$backend did not produce one runtime archive"
	/usr/bin/nm -g --defined-only "$archive" | awk '$3 ~ /^_/ {print $3}' | LC_ALL=C sort -u > "$tmp/$backend.symbols"
	if ! "$clang" -isysroot "$sdk" "$root/tests/toolchain/fixtures/native_runtime_abi/consumer.c" "$archive" -o "$tmp/$backend-abi" > "$tmp/$backend.link.log" 2>&1; then
		cat "$tmp/$backend.link.log" >&2; fail "$backend private ABI link failed"
	fi
	if ! "$tmp/$backend-abi" > "$tmp/abi.stdout" 2> "$tmp/abi.stderr"; then
		cat "$tmp/abi.stdout" "$tmp/abi.stderr" >&2; fail "$backend private ABI execution failed"
	fi
	cmp "$tmp/abi.expected" "$tmp/abi.stdout"
	cmp "$tmp/leak.expected" "$tmp/abi.stderr"
done
LC_ALL=C comm -23 "$tmp/llvm.symbols" "$tmp/darwin-arm64.symbols" > "$tmp/missing.symbols"
if [ -s "$tmp/missing.symbols" ]; then cat "$tmp/missing.symbols" >&2; fail 'native runtime lost established exports'; fi
printf 'Native runtime: direct/LLVM pipeline, worker policy, public symbols and private ownership ABI passed\n'

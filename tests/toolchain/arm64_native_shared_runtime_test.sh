#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: arm64_native_shared_runtime_test.sh COMPILER TARGET SYSROOT RUNNER}
target=${2:?target triple required}
sysroot=${3:?target sysroot required}
runner=${4:?runner taking the executable and shared runtime required}
work=$(mktemp -d "${TMPDIR:-/tmp}/meh-arm64-shared.XXXXXX")
cleanup() {
	status=$?
	if [ "$status" = 0 ]; then rm -rf "$work"; else printf 'ARM64 shared runtime test artefacts: %s\n' "$work" >&2; fi
}
trap cleanup EXIT
cc=$(sh "$root/scripts/llvm-tool.sh" clang "${ARM64_HOSTED_CC:-}" "$target")
linker=$(sh "$root/scripts/llvm-tool.sh" ld.lld "${ARM64_HOSTED_LD:-}" "$target")
reader=$(sh "$root/scripts/llvm-tool.sh" llvm-readelf "${ARM64_HOSTED_READELF:-}" "$target")
mkdir -p "$work/deny/bin"
cat > "$work/deny/bin/blocked" <<'SH'
#!/bin/sh
printf '%s\n' "$0" >> "$MEH_DENIED_TOOL_LOG"
exit 97
SH
chmod +x "$work/deny/bin/blocked"
for name in opt llc llvm-as llvm-link llvm-extract llvm-ar; do ln -s blocked "$work/deny/bin/$name"; done
export MEH_BACKEND=arm64-elf MEH_LLVM_PREFIX="$work/deny"
export MEH_DENIED_TOOL_LOG="$work/denied.log" MEH_CACHE_DIR="$work/cache"
"$compiler" build "$root/tests/toolchain/fixtures/arm64_elf_hosted/main.meh" --stdlib "$root/stdlib" \
	--target "$target" --runtime full --static-stdlib --cc "$cc" --linker "$linker" --sysroot "$sysroot" \
	--strip never -o "$work/programme"
runtime=$(find "$work" -type f -name libmeh_runtime_full.so)
test -f "$runtime"
"$reader" -d "$work/programme" > "$work/dependencies"
grep -q 'NEEDED.*\[libmeh_runtime_full.so\]' "$work/dependencies"
"$compiler" lib abi "$runtime" > "$work/runtime-abi.json"
grep -q '"runtimeOwnership":"embedded"' "$work/runtime-abi.json"
status=0
"$runner" "$work/programme" "$runtime" > "$work/stdout" || status=$?
if [ "$status" != 42 ] || ! grep -Fxq '17-native' "$work/stdout"; then
	printf 'ARM64 shared runtime programme returned %s (expected 42 and 17-native)\n' "$status" >&2
	cat "$work/stdout" >&2
	exit 1
fi
test ! -s "$MEH_DENIED_TOOL_LOG"
printf 'Native ARM64 shared runtime, ELF ABI contract and loader execution passed\n'

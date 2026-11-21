#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: arm64_native_shared_runtime_test.sh COMPILER TARGET SYSROOT RUNNER [shared-stdlib|static-stdlib]}
target=${2:?target triple required}
sysroot=${3:?target sysroot required}
runner=${4:?runner taking the executable and its providers required}
mode=${5:-shared-stdlib}
case "$mode" in
	shared-stdlib) set -- ;;
	static-stdlib) set -- --static-stdlib ;;
	*) printf 'Unknown standard-library mode: %s\n' "$mode" >&2; exit 2 ;;
esac
work=$(mktemp -d "${TMPDIR:-/tmp}/meh-arm64-shared.XXXXXX")
cleanup() {
	status=$?
	if [ "$status" = 0 ]; then rm -rf "$work"; else printf 'ARM64 shared runtime test artefacts: %s\n' "$work" >&2; fi
}
trap cleanup EXIT
if [ "${ARM64_HOSTED_LD:-}" = mld ]; then
	set -- --linker=mld "$@"
else
	cc=$(sh "$root/scripts/llvm-tool.sh" clang "${ARM64_HOSTED_CC:-}" "$target")
	linker=$(sh "$root/scripts/llvm-tool.sh" ld.lld "${ARM64_HOSTED_LD:-}" "$target")
	set -- --cc "$cc" --linker "$linker" "$@"
fi
reader=$(sh "$root/scripts/llvm-tool.sh" llvm-readelf "${ARM64_HOSTED_READELF:-}" "$target")
mkdir -p "$work/deny/bin"
cat > "$work/deny/bin/blocked" <<'SH'
#!/bin/sh
printf '%s\n' "$0" >> "$MEH_DENIED_TOOL_LOG"
exit 97
SH
chmod +x "$work/deny/bin/blocked"
for name in opt llc llvm-as llvm-link llvm-extract llvm-ar llvm-strip; do ln -s blocked "$work/deny/bin/$name"; done
unset MEH_BACKEND
export MEH_LLVM_PREFIX="$work/deny"
export MEH_DENIED_TOOL_LOG="$work/denied.log" MEH_CACHE_DIR="$work/cache"
"$compiler" build "$root/tests/toolchain/fixtures/arm64_elf_hosted/main.meh" --stdlib "$root/stdlib" \
	--target "$target" --runtime full --sysroot "$sysroot" \
	-o "$work/programme" "$@"
runtime=$(find "$work" -type f -name libmeh_runtime_full.so)
test -f "$runtime"
"$reader" -d "$work/programme" > "$work/dependencies"
grep -q 'NEEDED.*\[libmeh_runtime_full.so\]' "$work/dependencies"
"$reader" -S "$work/programme" > "$work/sections"
if grep -q '\.symtab' "$work/sections"; then
	printf 'Default native executable link retained the static symbol table\n' >&2
	exit 1
fi
"$compiler" lib abi "$runtime" > "$work/runtime-abi.json"
grep -q '"runtimeOwnership":"embedded"' "$work/runtime-abi.json"
set -- "$work/programme" "$runtime"
if [ "$mode" = shared-stdlib ]; then
	stdlib=$(find "$work" -type f -name libmeh_std_full.so)
	test -f "$stdlib"
	grep -q 'NEEDED.*\[libmeh_std_full.so\]' "$work/dependencies"
	"$reader" -d "$stdlib" > "$work/stdlib-dependencies"
	grep -q 'NEEDED.*\[libmeh_runtime_full.so\]' "$work/stdlib-dependencies"
	"$reader" --dyn-syms "$work/programme" > "$work/imports"
	grep -q 'UND.*mehfn\.strings\.Join' "$work/imports"
	grep -q 'UND.*mehfn\.json\.Parse' "$work/imports"
	"$compiler" lib abi "$stdlib" > "$work/stdlib-abi.json"
	grep -q '"runtimeOwnership":"external"' "$work/stdlib-abi.json"
	set -- "$@" "$stdlib"
fi
status=0
"$runner" "$@" > "$work/stdout" || status=$?
if [ "$status" != 42 ] || ! grep -Fxq '17-native' "$work/stdout"; then
	printf 'ARM64 shared runtime programme returned %s (expected 42 and 17-native)\n' "$status" >&2
	cat "$work/stdout" >&2
	exit 1
fi
test ! -s "$MEH_DENIED_TOOL_LOG"
printf 'Native ARM64 providers, ELF ABI contracts and loader execution passed (%s)\n' "$mode"

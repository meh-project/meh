#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: arm64_native_hosted_test.sh COMPILER TARGET SYSROOT [RUNNER]}
target=${2:?target triple required}
sysroot=${3:?target sysroot required}
runner=${4:-}
work=$(mktemp -d "${TMPDIR:-/tmp}/meh-arm64-hosted.XXXXXX")
cleanup() {
	status=$?
	if [ "$status" = 0 ]; then rm -rf "$work"; else printf 'ARM64 hosted test artefacts: %s\n' "$work" >&2; fi
}
trap cleanup EXIT
cc=$(sh "$root/scripts/llvm-tool.sh" clang "${ARM64_HOSTED_CC:-}" "$target")
linker=$(sh "$root/scripts/llvm-tool.sh" ld.lld "${ARM64_HOSTED_LD:-}" "$target")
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
set -- --static-runtime --static-stdlib
case "$target" in *-linux-*) set -- "$@" --static ;; esac
build_programme() {
	"$compiler" build "$root/tests/toolchain/fixtures/arm64_elf_hosted/main.meh" --stdlib "$root/stdlib" \
		--target "$target" --runtime full --cc "$cc" --linker "$linker" --sysroot "$sysroot" --strip never -o "$work/programme" "$@"
}
build_programme "$@"
if ! build_programme --force "$@" > "$work/warm.log" 2>&1 ||
	! grep -F 'libmeh_runtime.a: up to date (cached)' "$work/warm.log"; then
	printf 'Native ARM64 hosted build failed to reuse the runtime archive\n' >&2
	cat "$work/warm.log" >&2
	exit 1
fi
test ! -s "$MEH_DENIED_TOOL_LOG"
status=0
if [ -n "$runner" ]; then "$runner" "$work/programme" > "$work/stdout" || status=$?
else "$work/programme" > "$work/stdout" || status=$?
fi
if [ "$status" != 42 ] || ! grep -Fxq '17-native' "$work/stdout"; then
	printf 'ARM64 hosted programme returned %s (expected 42)\n' "$status" >&2
	cat "$work/stdout" >&2
	exit 1
fi
printf 'Native ARM64 hosted startup, owned strings, C stack arguments, coroutine completion and archive reuse passed\n'

#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: arm64_native_dynlib_test.sh COMPILER TARGET SYSROOT RUNNER}
target=${2:?target triple required}
sysroot=${3:?target sysroot required}
runner=${4:?runner taking the executable and its libraries required}
work=$(mktemp -d "${TMPDIR:-/tmp}/meh-arm64-dynlib.XXXXXX")
cleanup() {
	status=$?
	if [ "$status" = 0 ]; then rm -rf "$work"; else printf 'ARM64 dynlib test artefacts: %s\n' "$work" >&2; fi
}
trap cleanup EXIT
cc=$(sh "$root/scripts/llvm-tool.sh" clang "${ARM64_HOSTED_CC:-}" "$target")
linker=$(sh "$root/scripts/llvm-tool.sh" ld.lld "${ARM64_HOSTED_LD:-}" "$target")
reader=$(sh "$root/scripts/llvm-tool.sh" llvm-readelf "${ARM64_HOSTED_READELF:-}" "$target")
fixture="$root/tests/toolchain/fixtures/arm64_elf_dynlib"
cp -R "$fixture/project" "$work/project"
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
build() {
	"$compiler" build "$@" --stdlib "$root/stdlib" --target "$target" --runtime full \
		--static-stdlib --cc "$cc" --linker "$linker" --sysroot "$sysroot" --strip never
}
project="$work/project"
build "$project"
library="$project/libtickets.so"
runtime=$(find "$project" -type f -name libmeh_runtime_full.so)
test -f "$runtime"
"$reader" -d "$project/programme" > "$work/dependencies"
grep -q 'NEEDED.*\[libtickets.so\]' "$work/dependencies"
"$reader" --dyn-syms --wide "$library" > "$work/exports"
raw=$(awk '/meh\.abi\.[0-9]+\.tickets\.StackCheck$/ { print $NF }' "$work/exports")
test -n "$raw"
run_control() {
	status=0
	"$runner" "$1" "$runtime" "$library" > "$work/stdout" || status=$?
	if [ "$status" != 42 ] || ! grep -Fxq "$2" "$work/stdout"; then
		printf 'ARM64 dynlib control returned %s (expected 42 and %s)\n' "$status" "$2" >&2
		cat "$work/stdout" >&2
		exit 1
	fi
}
run_control "$project/programme" 'ARM64 ELF imported ownership OK'
"$cc" --target="$target" --sysroot="$sysroot" --ld-path="$linker" -Wall -Wextra -Werror \
	-I "$project" "-DRAW_STACK_SYMBOL=\"$raw\"" "$fixture/caller.c" "$library" "$runtime" -o "$work/caller"
run_control "$work/caller" 'ARM64 ELF C and raw Meh calls OK'
if build "$project/app/main.meh" --static-runtime -o "$work/duplicate-runtime" > "$work/rejected.log" 2>&1; then
	printf 'ARM64 dynlib consumer accepted multiple runtime owners\n' >&2
	exit 1
fi
grep -q 'cannot prove a single runtime owner' "$work/rejected.log"
test ! -e "$work/duplicate-runtime"
test ! -s "$MEH_DENIED_TOOL_LOG"
printf 'Native ARM64 ELF shared library, managed transfer and C ABI passed\n'

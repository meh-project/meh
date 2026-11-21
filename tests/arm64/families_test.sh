#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:-$root/mehc/mehc}
families=${2:-'branches arithmetic integer_logic logical_immediate integer_bits integer_arithmetic memory_single memory_pair memory_literal scalar_float vector atomics system crc fixups'}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-arm64-families.XXXXXX")
cleanup() {
	status=$?
	if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'architecture test artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
export MEH_CACHE_DIR="$tmp/cache"
mc=$(sh "$root/scripts/llvm-tool.sh" llvm-mc)
/usr/bin/clang --version | head -1
"$mc" --version | head -1
for backend in '' llvm; do
	for family in $families; do
		if ! MEH_BACKEND="$backend" "$compiler" build "$root/tests/arm64/$family.meh" --stdlib "$root/stdlib" --static-runtime --static-stdlib --strip never -o "$tmp/test" --force > "$tmp/build.log" 2>&1; then
			cat "$tmp/build.log" >&2
			exit 1
		fi
		MEH_ARM64_ASSEMBLY="$tmp/instructions.s" "$tmp/test"
		apple_arch=armv8-a
		mc_features=-crc
		if [ "$family" = crc ]; then apple_arch=armv8-a+crc; mc_features=+crc; fi
		if [ "$family" = system ]; then mc_features=-crc,+el3; fi
		/usr/bin/clang -target arm64-apple-macos11 -march="$apple_arch" -c "$tmp/instructions.s" -o "$tmp/apple.o"
		MEH_ARM64_OBJECT="$tmp/apple.o" "$tmp/test"
		"$mc" -triple=aarch64-apple-macos11 -mattr="$mc_features" -filetype=obj "$tmp/instructions.s" -o "$tmp/llvm.o"
		MEH_ARM64_OBJECT="$tmp/llvm.o" "$tmp/test"
		if [ "$family" = crc ]; then
			for cpu in apple-m1 cortex-a76; do
				/usr/bin/clang -target arm64-apple-macos11 -mcpu="$cpu" -c "$tmp/instructions.s" -o "$tmp/apple.o"
				MEH_ARM64_OBJECT="$tmp/apple.o" "$tmp/test"
				"$mc" -triple=aarch64-apple-macos11 -mcpu="$cpu" -filetype=obj "$tmp/instructions.s" -o "$tmp/llvm.o"
				MEH_ARM64_OBJECT="$tmp/llvm.o" "$tmp/test"
			done
			printf 'crc32b w0, w1, w2\n' > "$tmp/unsupported.s"
			if "$mc" -triple=aarch64-apple-macos11 -mattr=-crc -filetype=obj "$tmp/unsupported.s" -o "$tmp/unsupported.o" > "$tmp/unsupported-llvm.log" 2>&1; then
				printf 'LLVM assembler accepted CRC without its feature\n' >&2; exit 1
			fi
			if ! grep -q 'instruction requires: crc' "$tmp/unsupported-llvm.log"; then
				cat "$tmp/unsupported-llvm.log" >&2; exit 1
			fi
		fi
	done
done

#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:-$root/mehc/mehc}
source=${2:-$root/tests/object/macho_relocations.meh}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-macho-relocations.XXXXXX")
cleanup() {
	status=$?
	if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Mach-O relocation test artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
. "$root/tests/object/source_groups.sh"
source=$(object_test_source "$source" "$tmp/unit-source" "$root/tests/object/reloccheck")
run() {
	if ! "$@" > "$tmp/command.log" 2>&1; then
		printf 'failed command: %s\n' "$*" >&2
		cat "$tmp/command.log" >&2; exit 1
	fi
}
export MEH_CACHE_DIR="$tmp/cache"
fixtures="$root/tests/object/macho_relocations"
out="$tmp/objects with spaces"
mkdir -p "$out"
mc=$(sh "$root/scripts/llvm-tool.sh" llvm-mc)
reader=$(sh "$root/scripts/llvm-tool.sh" llvm-readobj)
lld=$(sh "$root/scripts/llvm-tool.sh" ld64.lld)
/usr/bin/clang --version | head -1
"$mc" --version | head -1
run /usr/bin/clang -target arm64-apple-macos11 -c "$fixtures/control.s" -o "$out/apple.o"
run "$mc" -triple=aarch64-apple-macos11 -filetype=obj "$fixtures/control.s" -o "$out/llvm.o"
run /usr/bin/clang -target arm64-apple-macos11 -c "$fixtures/provider.c" -o "$out/provider.o"
run /usr/bin/clang -target arm64-apple-macos11 -c "$fixtures/provider.s" -o "$out/jump.o"
for backend in '' llvm; do
	run env MEH_BACKEND="$backend" "$compiler" build "$source" --stdlib "$root/stdlib" --static-runtime --static-stdlib --strip never -o "$tmp/test" --force
	for control in apple llvm; do
		MEH_MACHO_RELOCATION_OUTPUT="$out/generated.o" MEH_MACHO_RELOCATION_CONTROL="$out/$control.o" "$tmp/test"
	done
	if [ -f "$out/generated.o.local.s" ]; then
		run /usr/bin/clang -target arm64-apple-macos11 -c "$out/generated.o.local.s" -o "$out/local-apple.o"
		run "$mc" -triple=aarch64-apple-macos11 -filetype=obj "$out/generated.o.local.s" -o "$out/local-llvm.o"
		for control in apple llvm; do
			MEH_MACHO_RELOCATION_OUTPUT="$out/generated.o" MEH_LOCAL_DISPLACEMENT_CONTROL="$out/local-$control.o" "$tmp/test"
		done
	fi
	run "$reader" --relocations --expand-relocs "$out/generated.o"
	for kind in UNSIGNED SUBTRACTOR BRANCH26 PAGE21 PAGEOFF12 GOT_LOAD_PAGE21 GOT_LOAD_PAGEOFF12 POINTER_TO_GOT TLVP_LOAD_PAGE21 TLVP_LOAD_PAGEOFF12 ADDEND; do
		grep -q "ARM64_RELOC_$kind" "$tmp/command.log"
	done
	run "$reader" --relocations --expand-relocs "$out/generated.o.bounds.o"
	for linker in apple lld; do
		for object in generated apple llvm; do
			if [ "$linker" = apple ]; then
				run /usr/bin/clang "$fixtures/driver.c" "$out/$object.o" "$out/provider.o" "$out/jump.o" -Wl,-dead_strip -o "$out/test"
			else
				run /usr/bin/clang -fuse-ld="$lld" "$fixtures/driver.c" "$out/$object.o" "$out/provider.o" "$out/jump.o" -Wl,-dead_strip -o "$out/test"
			fi
			"$out/test"
		done
		run /usr/bin/ar rcs "$out/librelocations.a" "$out/generated.o" "$out/provider.o" "$out/jump.o"
		if [ "$linker" = apple ]; then
			run /usr/bin/clang "$fixtures/driver.c" "$out/librelocations.a" -o "$out/test"
			run /usr/bin/clang -dynamiclib "$out/generated.o" "$out/provider.o" "$out/jump.o" -Wl,-install_name,@rpath/librelocations.dylib -o "$out/librelocations.dylib"
		else
			run /usr/bin/clang -fuse-ld="$lld" "$fixtures/driver.c" "$out/librelocations.a" -o "$out/test"
			run /usr/bin/clang -fuse-ld="$lld" -dynamiclib "$out/generated.o" "$out/provider.o" "$out/jump.o" -Wl,-install_name,@rpath/librelocations.dylib -o "$out/librelocations.dylib"
		fi
		"$out/test"
		run /usr/bin/clang "$fixtures/driver.c" -L "$out" -lrelocations -Wl,-rpath,"$out" -o "$out/test"
		"$out/test"
	done
done
printf 'Mach-O relocations: both backends, assembler byte/record comparisons, Apple ld/LLD, TLS, archives and dylibs passed\n'

#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:-$root/mehc/mehc}
backends=${2:-'native llvm'}
mc=${AMD64_TEST_LLVM_MC:?Set AMD64_TEST_LLVM_MC}
reader=${AMD64_TEST_READOBJ:?Set AMD64_TEST_READOBJ}
lld=${AMD64_TEST_LLD:?Set AMD64_TEST_LLD}
tmp=$(mktemp -d /tmp/meh-amd64-output.XXXXXX)
cleanup() {
	status=$?
	if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'structured amd64 artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
run() {
	if ! "$@" > "$tmp/command.log" 2>&1; then
		printf 'failed command: %s\n' "$*" >&2
		cat "$tmp/command.log" >&2; exit 1
	fi
}
export MEH_CACHE_DIR="$tmp/cache"
. "$root/tests/object/source_groups.sh"
source=$(object_test_source "$root/tests/object/amd64_output.meh" "$tmp/unit-source" "$root/tests/object/immediatecheck")
fixtures="$root/tests/object/amd64_output"
"$compiler" version
/usr/bin/clang --version | head -1
"$mc" --version | head -1
"$reader" --version | head -1
"$lld" --version
run /usr/bin/clang -target x86_64-apple-macos15 -c "$fixtures/control.s" -o "$tmp/apple.o"
run "$mc" -triple=x86_64-apple-macos15 -filetype=obj "$fixtures/control.s" -o "$tmp/llvm.o"
run /usr/bin/clang -target x86_64-apple-macos15 -c "$root/tests/object/amd64/provider.c" -o "$tmp/provider.o"
run /usr/bin/clang -target x86_64-apple-macos15 -c "$fixtures/provider.s" -o "$tmp/jump.o"
for backend in $backends; do
	if [ "$backend" = native ]; then backend=''; fi
	run env MEH_BACKEND="$backend" "$compiler" build "$source" --stdlib "$root/stdlib" --static-runtime --static-stdlib --strip never -o "$tmp/test" --force
	for control in apple llvm; do
		MEH_AMD64_OUTPUT_CONTROL="$tmp/$control.o" MEH_AMD64_OUTPUT_OBJECT="$tmp/native.o" "$tmp/test"
	done
	run "$reader" --file-headers --sections --symbols --relocations --expand-relocs "$tmp/native.o"
	cp "$tmp/command.log" "$tmp/inspection.log"
	for kind in UNSIGNED SUBTRACTOR SIGNED BRANCH GOT_LOAD GOT SIGNED_1 SIGNED_2 SIGNED_4 TLV; do rg -q "X86_64_RELOC_$kind" "$tmp/inspection.log"; done
	for linker in apple lld; do
		for control in native apple llvm; do
			if [ "$linker" = apple ]; then
				run /usr/bin/clang -target x86_64-apple-macos15 "$fixtures/driver.c" "$tmp/$control.o" "$tmp/provider.o" "$tmp/jump.o" -Wl,-dead_strip -o "$tmp/program"
			else
				run /usr/bin/clang -target x86_64-apple-macos15 -fuse-ld="$lld" "$fixtures/driver.c" "$tmp/$control.o" "$tmp/provider.o" "$tmp/jump.o" -Wl,-dead_strip -o "$tmp/program"
			fi
			run /usr/bin/arch -x86_64 "$tmp/program"
			run /usr/bin/nm "$tmp/program"
			if rg -q ' _unused_path$' "$tmp/command.log"; then printf 'unused atom was not stripped\n' >&2; exit 1; fi
			rg -q ' _other_path$' "$tmp/command.log"
		done
		run /usr/bin/ar rcs "$tmp/libnative.a" "$tmp/native.o"
		if [ "$linker" = apple ]; then
			run /usr/bin/clang -target x86_64-apple-macos15 "$fixtures/driver.c" "$tmp/libnative.a" "$tmp/provider.o" "$tmp/jump.o" -o "$tmp/program"
			run /usr/bin/clang -target x86_64-apple-macos15 -dynamiclib "$tmp/native.o" "$tmp/provider.o" "$tmp/jump.o" -Wl,-install_name,@rpath/libnative.dylib -o "$tmp/libnative.dylib"
		else
			run /usr/bin/clang -target x86_64-apple-macos15 -fuse-ld="$lld" "$fixtures/driver.c" "$tmp/libnative.a" "$tmp/provider.o" "$tmp/jump.o" -o "$tmp/program"
			run /usr/bin/clang -target x86_64-apple-macos15 -fuse-ld="$lld" -dynamiclib "$tmp/native.o" "$tmp/provider.o" "$tmp/jump.o" -Wl,-install_name,@rpath/libnative.dylib -o "$tmp/libnative.dylib"
		fi
		run /usr/bin/arch -x86_64 "$tmp/program"
		run /usr/bin/clang -target x86_64-apple-macos15 "$fixtures/driver.c" -L "$tmp" -lnative -Wl,-rpath,"$tmp" -o "$tmp/program"
		run /usr/bin/arch -x86_64 "$tmp/program"
	done
done
printf 'structured amd64: relaxation, assembler bytes/records, Apple ld/LLD, Rosetta, dead stripping, TLS, archives and dylibs passed\n'

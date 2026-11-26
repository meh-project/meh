#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:-$root/mehc/mehc}
backends=${2:-'native llvm'}
mc=${ELF_TEST_LLVM_MC:?Set ELF_TEST_LLVM_MC}
reader=${ELF_TEST_READOBJ:?Set ELF_TEST_READOBJ}
lld=${ELF_TEST_LLD:?Set ELF_TEST_LLD to ld.lld}
ar=${ELF_TEST_AR:?Set ELF_TEST_AR to a compatible ELF archive tool}
tmp=$(mktemp -d "${TMPDIR:-/tmp/meh-build}/meh-amd64-elf-output.XXXXXX")
cleanup() {
	status=$?
	if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'structured amd64 ELF artefacts: %s\n' "$tmp" >&2; fi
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
source=$(object_test_source "$root/tests/object/amd64_elf_output.meh" "$tmp/unit-source" "$root/tests/object/elfcheck" "$root/tests/object/immediatecheck")
fixtures="$root/tests/object/amd64_elf_output"
"$compiler" version
/usr/bin/clang --version | head -1
"$mc" --version | head -1
"$reader" --version | head -1
"$lld" --version
"$ar" --version | head -1
for fixture in control bindings; do
	run /usr/bin/clang -target x86_64-unknown-linux-gnu -c "$fixtures/$fixture.s" -o "$tmp/$fixture-apple.o"
	run "$mc" -triple=x86_64-unknown-linux-gnu -filetype=obj "$fixtures/$fixture.s" -o "$tmp/$fixture-llvm.o"
done
run /usr/bin/clang -target x86_64-unknown-linux-gnu -c "$fixtures/override.s" -o "$tmp/override.o"
run /usr/bin/clang -target x86_64-unknown-linux-gnu -g -fno-addrsig -c "$root/tests/object/elf_writer/provider.c" -o "$tmp/provider.o"
mkdir "$tmp/no-tools"
for backend in $backends; do
	if [ "$backend" = native ]; then backend=''; fi
	run env MEH_BACKEND="$backend" "$compiler" build "$source" --stdlib "$root/stdlib" --static-runtime --static-stdlib --strip never -o "$tmp/test" --force
	for control in apple llvm; do
		MEH_AMD64_ELF_CONTROL="$tmp/control-$control.o" MEH_AMD64_ELF_OUTPUT="$tmp/native.o" MEH_AMD64_ELF_BINDINGS="$tmp/bindings-native.o" MEH_AMD64_ELF_RUNTIME="$tmp/runtime-native.o" "$tmp/test"
	done
	# The running producer emits objects with no tool on PATH; this is not yet
	# the compiler's full LLVM-free cold-build acceptance gate.
	run env PATH="$tmp/no-tools" MEH_LLVM_PREFIX="$tmp/no-tools" MEH_AMD64_ELF_OUTPUT="$tmp/no-tools.o" MEH_AMD64_ELF_RUNTIME="$tmp/runtime-no-tools.o" "$tmp/test"
	run /usr/bin/cmp "$tmp/native.o" "$tmp/no-tools.o"
	run /usr/bin/cmp "$tmp/runtime-native.o" "$tmp/runtime-no-tools.o"
	if [ -f "$tmp/runtime-first.o" ]; then
		run /usr/bin/cmp "$tmp/runtime-first.o" "$tmp/runtime-native.o"
	else
		cp "$tmp/runtime-native.o" "$tmp/runtime-first.o"
	fi
	run "$reader" --file-headers --sections --symbols --relocations --expand-relocs "$tmp/native.o"
	cp "$tmp/command.log" "$tmp/inspection.log"
	for kind in 64 PC32 PLT32 GOTPCREL REX_GOTPCRELX GOTTPOFF TPOFF32 TPOFF64 DTPOFF32 DTPOFF64 PC64; do rg -q "R_X86_64_$kind " "$tmp/inspection.log"; done
	for control in native apple llvm; do
		object="$tmp/native.o"
		if [ "$control" != native ]; then object="$tmp/control-$control.o"; fi
		run "$lld" -r "$object" "$tmp/provider.o" -o "$tmp/partial-$control.o"
		run "$reader" --file-headers --sections --symbols --relocations "$tmp/partial-$control.o"
		run "$lld" --gc-sections -e _start "$tmp/bindings-$control.o" "$tmp/override.o" -o "$tmp/program-$control"
		MEH_AMD64_ELF_LINKED="$tmp/program-$control" "$tmp/test"
		run "$lld" -shared -soname libbinding.so "$tmp/bindings-$control.o" "$tmp/override.o" -o "$tmp/libbinding-$control.so"
		MEH_AMD64_ELF_LINKED="$tmp/libbinding-$control.so" "$tmp/test"
	done
	run "$ar" rcs "$tmp/libnative.a" "$tmp/bindings-native.o"
	run "$lld" --gc-sections -u _start -e _start "$tmp/libnative.a" "$tmp/override.o" -o "$tmp/archive-program"
	MEH_AMD64_ELF_LINKED="$tmp/archive-program" "$tmp/test"
done
if [ -n "${ELF_TEST_RUNTIME_OUTPUT:-}" ]; then cp "$tmp/runtime-native.o" "$ELF_TEST_RUNTIME_OUTPUT"; fi
printf 'structured amd64 ELF: assembler controls, RELA, weak replacement, dynamic interposition, garbage collection, archives and shared links passed; target execution outstanding\n'

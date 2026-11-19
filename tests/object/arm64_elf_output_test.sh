#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:-$root/mehc/mehc}
backends=${2:-'native llvm'}
mc=${ELF_TEST_LLVM_MC:?Set ELF_TEST_LLVM_MC}
reader=${ELF_TEST_READOBJ:?Set ELF_TEST_READOBJ}
lld=${ELF_TEST_LLD:?Set ELF_TEST_LLD to ld.lld}
ar=${ELF_TEST_AR:?Set ELF_TEST_AR to a compatible ELF archive tool}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-arm64-elf-output.XXXXXX")
cleanup() {
	status=$?
	if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'structured ARM64 ELF artefacts: %s\n' "$tmp" >&2; fi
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
source=$(object_test_source "$root/tests/object/arm64_elf_output.meh" "$tmp/unit-source" "$root/tests/object/elfcheck")
fixtures="$root/tests/object/arm64_elf_output"
"$compiler" version
/usr/bin/clang --version | head -1
"$mc" --version | head -1
"$reader" --version | head -1
"$lld" --version
"$ar" --version | head -1
for fixture in control bindings; do
	run /usr/bin/clang -target aarch64-unknown-linux-gnu -c "$fixtures/$fixture.s" -o "$tmp/$fixture-apple.o"
	run "$mc" -triple=aarch64-unknown-linux-gnu -filetype=obj "$fixtures/$fixture.s" -o "$tmp/$fixture-llvm.o"
done
run /usr/bin/clang -target aarch64-unknown-linux-gnu -c "$fixtures/override.s" -o "$tmp/override.o"
run /usr/bin/clang -target aarch64-unknown-linux-gnu -g -fno-addrsig -c "$root/tests/object/elf_writer/provider.c" -o "$tmp/provider.o"
mkdir "$tmp/no-tools"
for backend in $backends; do
	if [ "$backend" = native ]; then backend=''; fi
	run env MEH_BACKEND="$backend" "$compiler" build "$source" --stdlib "$root/stdlib" --static-runtime --static-stdlib --strip never -o "$tmp/test" --force
	for control in apple llvm; do
		MEH_ARM64_ELF_CONTROL="$tmp/control-$control.o" MEH_ARM64_ELF_OUTPUT="$tmp/native.o" MEH_ARM64_ELF_BINDINGS="$tmp/bindings-native.o" "$tmp/test"
	done
	# The running producer emits objects with no tool on PATH; this is not yet
	# the compiler's full LLVM-free cold-build acceptance gate.
	run env PATH="$tmp/no-tools" MEH_LLVM_PREFIX="$tmp/no-tools" MEH_ARM64_ELF_OUTPUT="$tmp/no-tools.o" "$tmp/test"
	run /usr/bin/cmp "$tmp/native.o" "$tmp/no-tools.o"
	run "$reader" --file-headers --sections --symbols --relocations --expand-relocs "$tmp/native.o"
	cp "$tmp/command.log" "$tmp/inspection.log"
	for kind in ABS64 ABS32 PREL64 PREL32 JUMP26 CALL26 CONDBR19 TSTBR14 ADR_PREL_LO21 ADR_PREL_PG_HI21 ADD_ABS_LO12_NC LD_PREL_LO19 LDST8_ABS_LO12_NC LDST16_ABS_LO12_NC LDST32_ABS_LO12_NC LDST64_ABS_LO12_NC LDST128_ABS_LO12_NC ADR_GOT_PAGE LD64_GOT_LO12_NC TLSIE_ADR_GOTTPREL_PAGE21 TLSIE_LD64_GOTTPREL_LO12_NC TLSDESC_ADR_PAGE21 TLSDESC_LD64_LO12 TLSDESC_ADD_LO12 TLSDESC_CALL; do rg -q "R_AARCH64_$kind " "$tmp/inspection.log"; done
	for control in native apple llvm; do
		object="$tmp/native.o"
		if [ "$control" != native ]; then object="$tmp/control-$control.o"; fi
		run "$lld" -r "$object" "$tmp/provider.o" -o "$tmp/partial-$control.o"
		run "$reader" --file-headers --sections --symbols --relocations "$tmp/partial-$control.o"
		run "$lld" --gc-sections -e _start "$tmp/bindings-$control.o" "$tmp/override.o" -o "$tmp/program-$control"
		MEH_ARM64_ELF_LINKED="$tmp/program-$control" "$tmp/test"
		run "$lld" -shared -soname libbinding.so "$tmp/bindings-$control.o" "$tmp/override.o" -o "$tmp/libbinding-$control.so"
		MEH_ARM64_ELF_LINKED="$tmp/libbinding-$control.so" "$tmp/test"
	done
	run "$ar" rcs "$tmp/libnative.a" "$tmp/bindings-native.o"
	run "$lld" --gc-sections -u _start -e _start "$tmp/libnative.a" "$tmp/override.o" -o "$tmp/archive-program"
	MEH_ARM64_ELF_LINKED="$tmp/archive-program" "$tmp/test"
done
printf 'structured ARM64 ELF: assembler controls, RELA, weak replacement, dynamic interposition, garbage collection, archives and shared links passed; target execution outstanding\n'

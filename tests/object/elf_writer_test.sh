#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:-$root/mehc/mehc}
backends=${2:-'native llvm'}
mc=${ELF_TEST_LLVM_MC:?Set ELF_TEST_LLVM_MC}
reader=${ELF_TEST_READOBJ:?Set ELF_TEST_READOBJ}
lld=${ELF_TEST_LLD:?Set ELF_TEST_LLD to ld.lld}
tmp=$(mktemp -d /tmp/meh-elf-writer.XXXXXX)
cleanup() {
	status=$?
	if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'ELF writer artefacts: %s\n' "$tmp" >&2; fi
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
source=$(object_test_source "$root/tests/object/elf_writer.meh" "$tmp/unit-source")
fixtures="$root/tests/object/elf_writer"
/usr/bin/clang --version | head -1
"$mc" --version | head -1
"$reader" --version | head -1
"$lld" --version
for architecture in amd64 arm64; do
	triple=x86_64-unknown-linux-gnu
	if [ "$architecture" = arm64 ]; then triple=aarch64-unknown-linux-gnu; fi
	run /usr/bin/clang -target "$triple" -c "$fixtures/$architecture.s" -o "$tmp/$architecture-apple.o"
	run "$mc" -triple="$triple" -filetype=obj "$fixtures/$architecture.s" -o "$tmp/$architecture-llvm.o"
	run /usr/bin/clang -target "$triple" -g -funwind-tables -fno-addrsig -c "$fixtures/provider.c" -o "$tmp/$architecture-provider.o"
done
for backend in $backends; do
	if [ "$backend" = native ]; then backend=''; fi
	run env MEH_BACKEND="$backend" "$compiler" build "$source" --stdlib "$root/stdlib" --static-runtime --static-stdlib --strip never -o "$tmp/test" --force
	for architecture in amd64 arm64; do
		for control in apple llvm provider; do
			MEH_ELF_INPUT="$tmp/$architecture-$control.o" "$tmp/test"
			run "$reader" --file-headers --sections --symbols --relocations --expand-relocs "$tmp/$architecture-$control.o.native.o"
		done
		for control in apple llvm; do
			run "$lld" -r "$tmp/$architecture-$control.o.native.o" "$tmp/$architecture-provider.o.native.o" -o "$tmp/$architecture-linked.o"
			run "$reader" --file-headers --sections --symbols --relocations "$tmp/$architecture-linked.o"
		done
	done
done
printf 'ELF64 writer: both architectures, independent assembler/C objects, debug/unwind/TLS and LLD partial links passed; target execution outstanding\n'

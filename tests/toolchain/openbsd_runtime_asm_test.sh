#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-openbsd-runtime.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

. "$root/tests/object/inspector.sh"
build_object_inspector "$root" "$tmp" "${MEH:-$root/mehc/mehc}"

command -v clang >/dev/null 2>&1 || {
	echo "openbsd runtime assembly: clang not found" >&2
	exit 1
}

check_target()
{
	arch=$1
	triple=$2
	for source in "$root"/stdlib/runtime/asm/*openbsd_"$arch".s
	do
		object="$tmp/$(basename "$source" .s).o"
		clang --target="$triple" -c "$source" -o "$object"
	done
	object_symbols=$("$object_inspector" -g "$tmp/context_openbsd_$arch.o" "$tmp/syscall_openbsd_$arch.o" "$tmp/crc32_native_openbsd_$arch.o" "$tmp/crc32_update_openbsd_$arch.o" "$tmp/bridge_alias_openbsd_$arch.o" "$tmp/errno_alias_openbsd_$arch.o") || exit 1
	for symbol in strlen bzero meh_ctx_switch meh_ctx_restore meh_morestack meh_syscall6 meh_crc32_ieee_native meh_crc32_ieee_update_native meh_native_mutex_lock meh_runtime_errno meh_alloc meh_alloc_bytes meh_retain meh_release meh_chan_new meh_str_new meh_str_from_cstring meh_list_new meh_map_new meh_map_set meh_map_get meh_map_delete meh_map_len meh_map_iter meh_map_retain meh_map_release
	do
		if ! printf '%s\n' "$object_symbols" | grep -q "[[:space:]]$symbol$"
		then
			echo "openbsd runtime assembly ($arch): missing $symbol" >&2
			exit 1
		fi
	done
	object_symbols=$("$object_inspector" -u "$tmp/context_openbsd_$arch.o") || exit 1
	if printf '%s\n' "$object_symbols" | grep -Eq '[[:space:]](localtime_r|gmtime_r)([[:space:]]|$)'
	then
		echo "openbsd runtime assembly ($arch): depends on a libc calendar wrapper" >&2
		exit 1
	fi
}

for constants in "$root"/stdlib/runtime/syscall_openbsd_arm64.meh "$root"/stdlib/runtime/syscall_openbsd_x86_64.meh
do
	for expected in 'const SyscallGetcwd:uint64 = 304' 'const SyscallFchmodat:uint64 = 314' 'const SyscallGetrandom:uint64 = 7' 'const RandomMaxChunk:uint64 = 256'
	do
		grep -Fqx "$expected" "$constants" || { echo "openbsd runtime assembly: missing ABI constant $expected" >&2; exit 1; }
	done
done

check_target x86_64 x86_64-unknown-openbsd
check_target arm64 aarch64-unknown-openbsd
echo "openbsd runtime assembly: x86_64 and arm64 sources compile and export required symbols"

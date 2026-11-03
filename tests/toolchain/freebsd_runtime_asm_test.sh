#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-freebsd-runtime.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

. "$root/tests/object/inspector.sh"
build_object_inspector "$root" "$tmp" "${MEH:-$root/mehc/mehc}"

command -v clang >/dev/null 2>&1 || {
	echo "freebsd runtime assembly: clang not found" >&2
	exit 1
}

for target in x86_64 arm64
do
	for source in "$root"/stdlib/runtime/asm/*freebsd_"$target".s
	do
		object="$tmp/$(basename "$source" .s).o"
		clang --target="${target/arm64/aarch64}-unknown-freebsd" -c "$source" -o "$object"
	done
done

for target in x86_64 arm64
do
	for symbol in strlen bzero meh_ctx_switch meh_ctx_restore meh_morestack meh_syscall6 meh_crc32_ieee_native meh_crc32_ieee_update_native meh_native_mutex_lock meh_runtime_errno meh_alloc meh_alloc_bytes meh_retain meh_release meh_chan_new meh_str_new meh_str_from_cstring meh_list_new meh_map_new meh_map_set meh_map_get meh_map_delete meh_map_len meh_map_iter meh_map_retain meh_map_release
	do
		object_symbols=$("$object_inspector" -g "$tmp/context_freebsd_"$target".o" "$tmp/syscall_freebsd_"$target".o" "$tmp/crc32_native_freebsd_"$target".o" "$tmp/crc32_update_freebsd_"$target".o" "$tmp/bridge_alias_freebsd_"$target".o" "$tmp/errno_alias_freebsd_"$target".o") || exit 1
		if ! printf '%s\n' "$object_symbols" | grep -q "[[:space:]]$symbol$"
		then
			echo "freebsd runtime assembly ($target): missing $symbol" >&2
			exit 1
		fi
	done
done

for target in x86_64 arm64
do
	object_symbols=$("$object_inspector" -u "$tmp/context_freebsd_$target.o") || exit 1
	if printf '%s\n' "$object_symbols" | grep -Eq '[[:space:]](localtime_r|gmtime_r)([[:space:]]|$)'
	then
		echo "freebsd runtime assembly ($target): depends on a libc calendar wrapper" >&2
		exit 1
	fi
	object_symbols=$("$object_inspector" -u "$tmp/context_freebsd_$target.o") || exit 1
	if printf '%s\n' "$object_symbols" | grep -Eq '[[:space:]]clock_gettime([[:space:]]|$)'
	then
		echo "freebsd runtime assembly ($target): depends on the libc clock wrapper" >&2
		exit 1
	fi
done

echo "freebsd runtime assembly: x86_64 and arm64 sources compile and export required symbols"

#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-linux-runtime.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

. "$root/tests/object/inspector.sh"
build_object_inspector "$root" "$tmp" "${MEH:-$root/mehc/mehc}"

command -v clang >/dev/null 2>&1 || {
	echo "linux runtime assembly: clang not found" >&2
	exit 1
}

for target in x86_64 arm64
do
	for source in "$root"/stdlib/runtime/asm/*linux_"$target".s
	do
		object="$tmp/$(basename "$source" .s).o"
		clang --target="${target/arm64/aarch64}-unknown-linux-gnu" -c "$source" -o "$object"
	done
done

for target in x86_64 arm64
do
	objects="$tmp"/*linux_"$target".o
	# Linux uses pthread_create/join for the runtime worker pool.  Keep the
	# audit focused on wrappers that must not leak into the freestanding
	# assembly: time/TLS helpers and sysconf remain forbidden.
	object_symbols=$("$object_inspector" -u $objects) || exit 1
	if printf '%s\n' "$object_symbols" | grep -Eq '[[:space:]](localtime_r|gmtime_r|pthread_self|sysconf)([[:space:]]|$)'
	then
		echo "linux runtime assembly ($target): depends on a libc or pthread wrapper" >&2
		exit 1
	fi
done

for target in x86_64 arm64
do
	for symbol in strlen bzero meh_ctx_switch meh_ctx_restore meh_morestack meh_syscall6 meh_crc32_ieee_native meh_crc32_ieee_update_native meh_native_mutex_lock meh_runtime_errno meh_alloc meh_alloc_bytes meh_retain meh_release meh_chan_new meh_str_new meh_str_from_cstring meh_list_new meh_map_new meh_map_set meh_map_get meh_map_delete meh_map_len meh_map_iter meh_map_retain meh_map_release
	do
		object_symbols=$("$object_inspector" -g "$tmp/context_linux_$target.o" "$tmp/syscall_linux_$target.o" "$tmp/crc32_native_linux_$target.o" "$tmp/crc32_update_linux_$target.o" "$tmp/bridge_alias_linux_$target.o" "$tmp/errno_alias_linux_$target.o") || exit 1
		if ! printf '%s\n' "$object_symbols" | grep -q "[[:space:]]$symbol$"
		then
			echo "linux runtime assembly ($target): missing $symbol" >&2
			exit 1
		fi
	done
done

crc_source="$root/tests/toolchain/fixtures/darwin_arm64_crc32/main.c"
if [ -n "${AMD64_RAW_RUNNER:-}" ]; then
	"${AMD64_FREESTANDING_LD:-ld.lld}" -r "$tmp/crc32_native_linux_x86_64.o" "$tmp/crc32_update_linux_x86_64.o" -o "$tmp/crc32.o"
	"$AMD64_RAW_RUNNER" "$tmp/crc32.o" "$crc_source"
elif [ "$(uname -s):$(uname -m)" = Linux:x86_64 ]; then
	"${CC:-cc}" -O2 -std=c11 -Wall -Wextra -Werror "$crc_source" "$tmp/crc32_native_linux_x86_64.o" "$tmp/crc32_update_linux_x86_64.o" -o "$tmp/crc32-test"
	"$tmp/crc32-test"
else
	printf 'SKIP Linux amd64 CRC execution: Linux host or AMD64_RAW_RUNNER required\n'
fi

echo "linux runtime assembly: x86_64 and arm64 sources compile and export required symbols"

#!/bin/sh
# Pin the BSD runtime assembly to the correct per-OS syscall numbers and clock
# IDs. OpenBSD's context assembly was once a byte-for-byte copy of NetBSD's, so
# a wrong number could silently pass the symbol checks.
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)

fail()
{
	echo "bsd runtime numbers: $*" >&2
	exit 1
}

# require_in_function FILE FUNCTION INSTRUCTION asserts that FUNCTION contains
# INSTRUCTION before the next .globl directive.
require_in_function()
{
	file=$1
	fn=$2
	expected=$3
	body=$(awk -v fn="$fn:" '
		index($0, fn) == 1 { inside = 1 }
		inside && /^\.globl / && index($0, fn) != 1 { exit }
		inside { print }
	' "$file")
	[ -n "$body" ] || fail "$file: function $fn not found"
	printf '%s\n' "$body" | grep -Fq -- "$expected" \
		|| fail "$file: $fn is missing '$expected'"
}

check()
{
	os=$1
	arch=$2
	shift 2
	file="$root/stdlib/runtime/asm/context_${os}_${arch}.s"
	[ -f "$file" ] || fail "missing $file"
	while [ "$#" -ge 2 ]
	do
		require_in_function "$file" "$1" "$2"
		shift 2
	done
}

check freebsd arm64 \
	meh_process_peak_rss 'mov x8, #117' \
	meh_monotonic_ns 'mov w0, #4' \
	meh_monotonic_ns 'mov x8, #232'
check freebsd x86_64 \
	meh_process_peak_rss 'movl $117, %eax' \
	meh_monotonic_ns 'movl $4, %edi' \
	meh_monotonic_ns 'movl $232, %eax'

check netbsd arm64 \
	meh_process_peak_rss 'mov x8, #445' \
	meh_native_thread_id 'mov x8, #311' \
	meh_monotonic_ns 'mov w0, #3' \
	meh_monotonic_ns 'mov x8, #427'
check netbsd x86_64 \
	meh_process_peak_rss 'movl $445, %eax' \
	meh_native_thread_id 'movl $311, %eax' \
	meh_monotonic_ns 'movl $3, %edi' \
	meh_monotonic_ns 'movl $427, %eax'

check openbsd arm64 \
	meh_process_peak_rss 'mov x8, #19' \
	meh_native_thread_id 'mov x8, #299' \
	meh_monotonic_ns 'mov w0, #3' \
	meh_monotonic_ns 'mov x8, #87'
check openbsd x86_64 \
	meh_process_peak_rss 'movl $19, %eax' \
	meh_native_thread_id 'movl $299, %eax' \
	meh_monotonic_ns 'movl $3, %edi' \
	meh_monotonic_ns 'movl $87, %eax'

echo "bsd runtime numbers: FreeBSD, NetBSD and OpenBSD syscall and clock IDs match"

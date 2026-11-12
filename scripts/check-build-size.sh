#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
directory=${1:-$root/build}
if [ ! -d "$directory" ]; then
	if [ ! -e "$directory" ]; then exit 0; fi
	printf 'error: build output path is not a directory\n' >&2
	exit 1
fi
report=$(du -sk "$directory") || { printf 'error: cannot measure build directory\n' >&2; exit 1; }
size_kib=${report%%[!0-9]*}
case "$size_kib" in ''|*[!0-9]*) printf 'error: invalid build size report\n' >&2; exit 1;; esac
bytes=$((size_kib * 1024))
if [ "$bytes" -ge 5000000000 ]; then
	printf 'error: build directory is %s bytes; clear obsolete output before further builds (5 GB limit)\n' "$bytes" >&2
	exit 1
fi
if [ "$bytes" -ge 4000000000 ]; then
	printf 'warning: build directory is %s bytes (4 GB warning, 5 GB limit)\n' "$bytes" >&2
fi

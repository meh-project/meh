#!/bin/sh
set -eu
directory=${1:-/tmp/meh-build}
if [ ! -d "$directory" ]; then
	if [ ! -e "$directory" ]; then exit 0; fi
	printf 'error: build output path is not a directory\n' >&2
	exit 1
fi
attempt=1
while ! report=$(du -sk "$directory" 2>&1); do
	# Compiler jobs remove their temporary trees while this scan is running.
	# Retry an interrupted scan, but keep persistent errors fatal and visible.
	if [ "$attempt" -ge 3 ]; then
		printf '%s\nerror: cannot measure build directory\n' "$report" >&2
		exit 1
	fi
	attempt=$((attempt + 1))
	sleep 1
done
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

#!/bin/sh
# Cross-link a FreeBSD amd64 executable from a non-FreeBSD host. The test is
# skipped unless MEH_FREEBSD_AMD64_SYSROOT points at an extracted FreeBSD amd64
# base (for example, the contents of the official base.txz).
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:-${MEH_BSD_COMPILER:-$root/build/mehc-selfhost}}
sysroot=${MEH_FREEBSD_AMD64_SYSROOT:-}
linker=${MEH_LINKER:-ld.lld}

if [ -z "$sysroot" ]; then
	echo "bsd cross link: skipped (set MEH_FREEBSD_AMD64_SYSROOT to a FreeBSD amd64 base)"
	exit 0
fi
if [ ! -f "$sysroot/usr/lib/crt1.o" ] || [ ! -f "$sysroot/usr/include/stdio.h" ]; then
	echo "bsd cross link: skipped (no usable sysroot at $sysroot)"
	exit 0
fi
if ! command -v "$linker" >/dev/null 2>&1; then
	echo "bsd cross link: skipped (linker not found: $linker)"
	exit 0
fi
if [ ! -x "$compiler" ]; then
	echo "bsd cross link: compiler not found: $compiler" >&2
	exit 1
fi

tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-bsd-cross.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

if ! MEH_CACHE_DIR="$tmp/cache" "$compiler" build "$root/tests/toolchain/bsd_cross_link.meh" \
	--stdlib "$root/stdlib" -T freebsd/x86_64 --sysroot "$sysroot" --linker "$linker" --static \
	-o "$tmp/hello" --force >"$tmp/build.log" 2>&1
then
	tail -120 "$tmp/build.log" >&2
	echo "bsd cross link: build failed" >&2
	exit 1
fi

magic=$(dd if="$tmp/hello" bs=1 count=4 2>/dev/null | od -An -tx1 | tr -d ' \n')
[ "$magic" = "7f454c46" ] || { echo "bsd cross link: not an ELF file ($magic)" >&2; exit 1; }
osabi=$(dd if="$tmp/hello" bs=1 skip=7 count=1 2>/dev/null | od -An -tu1 | tr -d ' \n')
[ "$osabi" = "9" ] || { echo "bsd cross link: ELF OSABI is $osabi, expected 9 (FreeBSD)" >&2; exit 1; }
machine=$(dd if="$tmp/hello" bs=1 skip=18 count=2 2>/dev/null | od -An -tu2 | tr -d ' \n')
[ "$machine" = "62" ] || { echo "bsd cross link: ELF machine is $machine, expected 62 (x86_64)" >&2; exit 1; }

echo "bsd cross link: linked a FreeBSD amd64 ELF from $sysroot"

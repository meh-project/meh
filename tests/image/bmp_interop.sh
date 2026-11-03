#!/bin/sh
set -eu

seed=$1
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-bmp-interop.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

if ! command -v magick >/dev/null 2>&1; then
	echo "bmp interop: skipped (ImageMagick not installed)"
	exit 0
fi

fail()
{
	echo "bmp interop: $*" >&2
	exit 1
}

MEH_RUNTIME="${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/v0/runtime/meh_runtime.cpp" \
	MEH_CACHE_DIR="$tmp/cache" "$seed" build "$root/tests/image/bmp_emit.meh" \
		-o "$tmp/bmp-emit" --force --opt=none >/dev/null || fail "could not build BMP emitter"
MEH_RUNTIME="${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/v0/runtime/meh_runtime.cpp" \
	MEH_CACHE_DIR="$tmp/inspect-cache" "$seed" build "$root/tests/image/bmp_inspect.meh" \
		-o "$tmp/bmp-inspect" --force --opt=none >/dev/null || fail "could not build BMP inspector"
"$tmp/bmp-emit" "$tmp/opaque.bmp" || fail "could not emit opaque BMP"
"$tmp/bmp-emit" "$tmp/alpha.bmp" alpha || fail "could not emit alpha BMP"

opaque=$(magick identify -format '%m %w %h' "$tmp/opaque.bmp")
alpha=$(magick identify -format '%m %w %h' "$tmp/alpha.bmp")
case "$opaque" in BMP*' 1 1') ;; *) fail "ImageMagick could not read opaque BMP: $opaque" ;; esac
case "$alpha" in BMP*' 1 1') ;; *) fail "ImageMagick could not read alpha BMP: $alpha" ;; esac

magick -size 2x1 'xc:rgb(1,2,3)' BMP3:"$tmp/external.bmp"
"$tmp/bmp-inspect" "$tmp/external.bmp" 2 1 1 2 3 || fail "could not decode ImageMagick BMP"

echo "bmp interop: ok"

#!/bin/sh
set -eu

seed=$1
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-png-interop.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

if ! command -v magick >/dev/null 2>&1; then
	echo "png interop: skipped (ImageMagick not installed)"
	exit 0
fi

fail()
{
	echo "png interop: $*" >&2
	exit 1
}

stage1=false
case "$seed" in
	*/standalone-v0/mehc) stage1=true ;;
esac

build_fixture()
{
	cache_name=$1
	source=$2
	output=$3
	if $stage1; then
		MEH_RUNTIME="${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/v0/runtime/meh_runtime.cpp" \
			MEH_CACHE_DIR="$tmp/$cache_name" "$seed" build \
			"$source" -o "$output" --force --opt=none >/dev/null
	else
		env -u MEH_RUNTIME -u MEH_RUNTIME_LIB \
			MEH_CACHE_DIR="$tmp/$cache_name" "$seed" build \
			"$source" --stdlib "$root/stdlib" --static-runtime --static-stdlib \
			-o "$output" --force --opt=none >/dev/null
	fi
}

build_fixture emit-cache "$root/tests/image/png_emit.meh" "$tmp/png-emit" || fail "could not build PNG emitter"
build_fixture inspect-cache "$root/tests/image/png_inspect.meh" "$tmp/png-inspect" || fail "could not build PNG inspector"

"$tmp/png-emit" "$tmp/meh.png" static || fail "could not emit PNG"
"$tmp/png-emit" "$tmp/meh.apng" apng || fail "could not emit APNG"

static=$(magick identify -format '%m %w %h' "$tmp/meh.png")
animated=$(magick identify -verbose "$tmp/meh.apng" | grep -c 'png:acTL: chunk was found' || true)
case "$static" in PNG*' 2 1') ;; *) fail "ImageMagick could not read PNG: $static" ;; esac
[ "$animated" -ge 1 ] || fail "ImageMagick did not recognise APNG control data"

magick -size 3x2 gradient:red-blue PNG24:"$tmp/external-rgb.png"
magick -size 3x2 gradient:red-blue -colors 8 PNG8:"$tmp/external-palette.png"
magick -size 3x2 gradient:black-white -colorspace Gray PNG8:"$tmp/external-gray.png"
magick -size 3x2 gradient:red-blue -interlace PNG PNG32:"$tmp/external-interlaced.png"
for fixture in "$tmp"/external-*.png
do
	"$tmp/png-inspect" "$fixture" 3 2 || fail "could not decode ImageMagick fixture: $fixture"
done

echo "png interop: ok"

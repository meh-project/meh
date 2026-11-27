#!/bin/sh
set -eu

seed=$1
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-image.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

fail()
{
	echo "image tests: $*" >&2
	exit 1
}

[ -x "$seed" ] || fail "compiler not found: $seed"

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

build_fixture test-cache "$root/tests/toolchain/imagepkg.meh" "$tmp/image-test" || fail "could not build image suite"
"$tmp/image-test" -q || fail "image suite failed"

build_fixture bmp-cache "$root/tests/image/bmppkg.meh" "$tmp/bmp-test" || fail "could not build BMP suite"
"$tmp/bmp-test" -q || fail "BMP suite failed"

"$root/tests/image/bmp_interop.sh" "$seed"

build_fixture png-cache "$root/tests/image/pngpkg.meh" "$tmp/png-test" || fail "could not build PNG suite"
"$tmp/png-test" -q || fail "PNG suite failed"

"$root/tests/image/png_interop.sh" "$seed"

build_fixture nil-build-cache "$root/tests/image/nil_image.meh" "$tmp/nil-image" || fail "could not build nil image fixture"
if "$tmp/nil-image" >"$tmp/nil-image.log" 2>&1; then
	fail "nil image access unexpectedly succeeded"
fi
grep -q 'nil dereference' "$tmp/nil-image.log" || fail "nil image access had no nil diagnostic"

echo "image tests: ok"

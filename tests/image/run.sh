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

[ -x "$seed" ] || fail "stage1 compiler not found: $seed"

MEH_RUNTIME="${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/v0/runtime/meh_runtime.cpp" \
	MEH_CACHE_DIR="$tmp/test-cache" "$seed" build \
		"$root/tests/toolchain/imagepkg.meh" -o "$tmp/image-test" --force --opt=none >/dev/null || fail "could not build image suite"
"$tmp/image-test" -q || fail "image suite failed"

MEH_RUNTIME="${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/v0/runtime/meh_runtime.cpp" \
	MEH_CACHE_DIR="$tmp/bmp-cache" "$seed" build \
		"$root/tests/image/bmppkg.meh" -o "$tmp/bmp-test" --force --opt=none >/dev/null || fail "could not build BMP suite"
"$tmp/bmp-test" -q || fail "BMP suite failed"

"$root/tests/image/bmp_interop.sh" "$seed"

MEH_RUNTIME="${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/v0/runtime/meh_runtime.cpp" \
	MEH_CACHE_DIR="$tmp/png-cache" "$seed" build \
		"$root/tests/image/pngpkg.meh" -o "$tmp/png-test" --force --opt=none >/dev/null || fail "could not build PNG suite"
"$tmp/png-test" -q || fail "PNG suite failed"

"$root/tests/image/png_interop.sh" "$seed"

MEH_RUNTIME="${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/v0/runtime/meh_runtime.cpp" \
	MEH_CACHE_DIR="$tmp/nil-build-cache" "$seed" build \
		"$root/tests/image/nil_image.meh" -o "$tmp/nil-image" --force --opt=none >/dev/null || fail "could not build nil image fixture"
if "$tmp/nil-image" >"$tmp/nil-image.log" 2>&1; then
	fail "nil image access unexpectedly succeeded"
fi
grep -q 'nil dereference' "$tmp/nil-image.log" || fail "nil image access had no nil diagnostic"

echo "image tests: ok"

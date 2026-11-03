#!/bin/sh
set -eu

seed=$1
root=$(CDPATH= cd -- "$(dirname -- "$0")/../../.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-xmlsvg.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

fail()
{
	echo "xmlsvg tests: $*" >&2
	exit 1
}

[ -x "$seed" ] || fail "stage1 compiler not found: $seed"

MEH_RUNTIME="${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/v0/runtime/meh_runtime.cpp" \
	MEH_CACHE_DIR="$tmp/cache" "$seed" build \
		--stdlib "$root/stdlib" \
		"$root/tests/formats/xmlsvg/xmlsvgpkg.meh" -o "$tmp/xmlsvg-test" --force --opt=none >/dev/null || fail "could not build XML/SVG suite"
"$tmp/xmlsvg-test" -q || fail "XML/SVG suite failed"

echo "xmlsvg tests: ok"

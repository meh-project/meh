#!/bin/sh
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
MEH=${MEH:-$ROOT/mehc/mehc}
TMP=$(mktemp -d "${TMPDIR:-/tmp}/meh-mzip-cli.XXXXXX")
trap 'rm -rf "$TMP"' EXIT HUP INT TERM

MEH_RUNTIME="${MEH_BOOTSTRAP_ROOT:-$ROOT/../meh-bootstrap}/v0/runtime/meh_runtime.cpp" \
	MEH_CACHE_DIR="$TMP/cache" "$MEH" build "$ROOT/experiments/mzip/main.meh" \
		-o "$TMP/mzip" --force >/dev/null

printf 'minimal mzip command round trip\n%.0s' 1 2 3 4 5 6 7 8 >"$TMP/plain"
"$TMP/mzip" "$TMP/plain" >/dev/null
test -f "$TMP/plain"
test -f "$TMP/plain.mzip"
if "$TMP/mzip" "$TMP/plain" >/dev/null 2>&1; then
	echo "mzip CLI overwrote an existing output" >&2
	exit 1
fi
"$TMP/mzip" -d -o "$TMP/decoded" "$TMP/plain.mzip" >/dev/null
cmp "$TMP/plain" "$TMP/decoded"
echo "mzip CLI: ok"

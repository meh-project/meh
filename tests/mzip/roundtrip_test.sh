#!/bin/sh
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
MEH=${MEH:-$ROOT/mehc/mehc}
TMP=$(mktemp -d "${TMPDIR:-/tmp}/meh-mzip.XXXXXX")
trap 'rm -rf "$TMP"' EXIT HUP INT TERM

MEH_RUNTIME="${MEH_BOOTSTRAP_ROOT:-$ROOT/../meh-bootstrap}/v0/runtime/meh_runtime.cpp" \
	MEH_CACHE_DIR="$TMP/cache" "$MEH" build "$ROOT/tests/mzip/roundtrip.meh" \
		-o "$TMP/roundtrip" --force >/dev/null

"$TMP/roundtrip" | grep -q '^mzip sequence ok$'
echo "mzip sequence: ok"

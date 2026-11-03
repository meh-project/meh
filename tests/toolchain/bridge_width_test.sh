#!/bin/sh
set -eu

compiler=${1:?compiler path required}
stdlib=${2:?stdlib path required}
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-bridge-width.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

fail()
{
	echo "bridge_width_test: $*" >&2
	exit 1
}

[ -x "$compiler" ] || fail "compiler not found: $compiler"

cp "$root/tests/extern/bridge_width/bridge_width.meh" "$tmp/"
cp "$root/tests/extern/bridge_width/bridge_width.c" "$tmp/"

MEH_RUNTIME="${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/v0/runtime/meh_runtime.cpp" MEH_CACHE_DIR="$tmp/seed-cache" \
	"$compiler" build --stdlib "$stdlib" "$root/mehc" -o "$tmp/mehc" --force >"$tmp/stage2.log" 2>&1 || {
	cat "$tmp/stage2.log" >&2
	fail "stage2 build failed"
}

env -u MEH_RUNTIME -u MEH_RUNTIME_LIB MEH_CACHE_DIR="$tmp/cache" \
	"$tmp/mehc" build --stdlib "$stdlib" "$tmp/bridge_width.meh" -o "$tmp/app" --force >"$tmp/build.log" 2>&1 || {
	cat "$tmp/build.log" >&2
	fail "build failed"
}
"$tmp/app" | grep -q "bridge widths ok" || fail "unexpected output"

echo "bridge widths: ok"

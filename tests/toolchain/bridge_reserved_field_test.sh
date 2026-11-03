#!/bin/sh
set -eu

compiler=${1:?compiler path required}
stdlib=${2:?stdlib path required}
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-bridge-reserved.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

fail()
{
	echo "bridge_reserved_field_test: $*" >&2
	exit 1
}

[ -x "$compiler" ] || fail "compiler not found: $compiler"

cp "$root/tests/extern/register_field/register_field.meh" "$tmp/"
cp "$root/tests/extern/register_field/register_field.c" "$tmp/"

env -u MEH_RUNTIME -u MEH_RUNTIME_LIB MEH_CACHE_DIR="$tmp/cache" \
	"$compiler" build --stdlib "$stdlib" "$tmp/register_field.meh" -o "$tmp/app" --force >"$tmp/build.log" 2>&1 || {
	cat "$tmp/build.log" >&2
	fail "build failed"
}
"$tmp/app" | grep -q "bridge reserved field ok" || fail "unexpected output"

echo "bridge reserved field: ok"

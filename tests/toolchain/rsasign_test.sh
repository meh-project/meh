#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:-}
if [ -z "$compiler" ]; then
	compiler=$root/build/mehc-selfhost
	[ -x "$compiler" ] || compiler=${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/mehc
fi
tmpd=$(mktemp -d)
trap 'rm -rf "$tmpd"' EXIT

MEH_CACHE_DIR="$tmpd/cache" "$compiler" build --stdlib "$root/stdlib" \
	"$root/tests/toolchain/rsasign.meh" -o "$tmpd/rsasign" >"$tmpd/build.log" 2>&1 || { tail -80 "$tmpd/build.log"; exit 1; }

start=$(date +%s)
"$tmpd/rsasign"
elapsed=$(($(date +%s) - start))
if [ "$elapsed" -gt 30 ]; then
	echo "rsa signing is too slow: ${elapsed}s" >&2
	exit 1
fi
echo "rsa signing vectors and fault checks ok"

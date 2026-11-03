#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: macho_key_boundaries_test.sh COMPILER}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
[ "$(uname -s):$(uname -m)" = Darwin:arm64 ] || exit 0
tmp=$(mktemp -d /tmp/meh-key-boundaries.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Mach-O key boundary artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
. "$root/tests/object/source_groups.sh"
source_macho_key_boundaries=$(object_test_source "$root/tests/object/macho_key_boundaries.meh" "$tmp/source-macho_key_boundaries")
for backend in '' llvm; do
 MEH_BACKEND="$backend" MEH_CACHE_DIR="$tmp/cache" "$compiler" build "$source_macho_key_boundaries" --stdlib "$root/stdlib" --runtime full --static-runtime --static-stdlib --strip always -o "$tmp/test"
 for mode in sections live providers arguments; do MEH_KEY_CASE="$mode" MEH_KEY_DIR="$tmp" "$tmp/test"; done
done

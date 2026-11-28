#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: macho_reexport_order_test.sh COMPILER}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
tmp=$(mktemp -d "${TMPDIR:-/tmp/meh-build}/meh-reexport-order.XXXXXX")
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Re-export order artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
. "$root/tests/object/source_groups.sh"
source_macho_reexport_order=$(object_test_source "$root/tests/object/macho_reexport_order.meh" "$tmp/source-macho_reexport_order")
mkdir -p "$tmp/sdk/usr/lib"
MEH_REEXPORT_ORDER_DIR="$tmp" MEH_CACHE_DIR="$tmp/cache" "$compiler" test \
	"$source_macho_reexport_order" --stdlib "$root/stdlib" \
	--static-runtime --static-stdlib --workers 1 --timeout 30

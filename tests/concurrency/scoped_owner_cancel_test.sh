#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${MEH:-$root/mehc/mehc}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-scoped-owner-cancel.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

env -u MEH_RUNTIME -u MEH_RUNTIME_LIB  \
	MEH_CACHE_DIR="$tmp/cache" MEHPROCS=2 \
	perl -e 'alarm 20; exec @ARGV' "$compiler" run \
	"$root/tests/concurrency/scoped_owner_cancel.meh" >"$tmp/out" 2>&1

echo "scoped owner cancellation: ok"

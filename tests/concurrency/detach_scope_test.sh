#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${MEH:-$root/mehc/mehc}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-detach-scope.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

fail()
{
	echo "detach scope: $*" >&2
	exit 1
}

env -u MEH_RUNTIME -u MEH_RUNTIME_LIB \
	MEH_CACHE_DIR="$tmp/cache" MEHPROCS=2 \
	perl -e 'alarm 30; exec @ARGV' "$compiler" run --stdlib "$root/stdlib" \
	"$root/tests/concurrency/detach_scope.meh" >"$tmp/out" 2>&1 \
	|| { cat "$tmp/out" >&2; fail "program failed"; }

grep -q '^parent done$' "$tmp/out" || { cat "$tmp/out" >&2; fail "parent did not finish"; }
grep -q '^worker done$' "$tmp/out" || { cat "$tmp/out" >&2; fail "worker did not finish"; }

# The detached worker wakes after a sleep, so the parent must print first. If
# the enclosing scope joined it, the worker would print first or the program
# would deadlock before "parent done".
parent_line=$(grep -n '^parent done$' "$tmp/out" | head -n 1 | cut -d: -f1)
worker_line=$(grep -n '^worker done$' "$tmp/out" | head -n 1 | cut -d: -f1)
[ "$parent_line" -lt "$worker_line" ] || { cat "$tmp/out" >&2; fail "parent waited for the detached worker"; }

echo "detach scope: ok"

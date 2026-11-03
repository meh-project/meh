#!/bin/sh
set -eu

root="$(cd "$(dirname "$0")/../.." && pwd)"
compiler="${1:-${MEH:-$root/mehc/mehc}}"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/meh-select-direct.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

fail()
{
	echo "select_unbuffered_direct: $*" >&2
	exit 1
}

[ -x "$compiler" ] || fail "compiler not found: $compiler"
export MEH_CACHE_DIR="$tmp/cache"

for workers in 1 10
do
	log="$tmp/run-$workers.log"
	if ! env -u MEH_RUNTIME -u MEH_RUNTIME_LIB MEHPROCS="$workers" \
		"$compiler" test "$root/tests/concurrency/select_unbuffered_direct.meh" \
		--force >"$log" 2>&1
	then
		cat "$log" >&2
		fail "select direct fixture failed with MEHPROCS=$workers"
	fi
	grep -q 'ok testUnbufferedChecksum' "$log" || {
		cat "$log" >&2
		fail "select direct fixture did not report checksum test with MEHPROCS=$workers"
	}
done

echo "concurrency direct select: ok"

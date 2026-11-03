#!/bin/sh
set -eu

root="$(cd "$(dirname "$0")/../.." && pwd)"
compiler="${MEH:-$root/mehc/mehc}"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/meh-concurrency-state.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

export MEH_RUNTIME="${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/v0/runtime/meh_runtime.cpp"
export MEH_CACHE_DIR="$tmp/cache"

MEHPROCS="${MEHPROCS:-4}" "$compiler" test "$root/tests/concurrency/state_transitions.meh" --force >"$tmp/state.out" 2>&1 || {
	cat "$tmp/state.out" >&2
	exit 1
}
grep -q 'ok testCloseWakesReceiver' "$tmp/state.out"
grep -q 'ok testCancelParkedReceiver' "$tmp/state.out"
grep -q 'ok testWaitgroupReuse' "$tmp/state.out"
grep -q 'ok testSynchronisationResults' "$tmp/state.out"

for fixture in waitgroup_negative_add waitgroup_negative_done
do
	if perl -e 'alarm 15; exec @ARGV' "$compiler" run \
		"$root/tests/concurrency/$fixture.meh" >"$tmp/$fixture.out" 2>&1
	then
		cat "$tmp/$fixture.out" >&2
		echo "state_transitions: $fixture unexpectedly succeeded" >&2
		exit 1
	fi
	grep -q 'waitgroup' "$tmp/$fixture.out"
done

echo "concurrency state transitions: ok"

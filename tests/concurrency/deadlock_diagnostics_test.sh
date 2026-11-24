#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${MEH:-$root/mehc/mehc}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-deadlock-diagnostics.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

fail()
{
	echo "deadlock_diagnostics_test: $*" >&2
	exit 1
}

[ -x "$compiler" ] || fail "stage2 compiler not found: $compiler"
timeout=$(command -v gtimeout || command -v timeout)

run_fixture()
{
	fixture=$1
	pattern=$2
	binary="$tmp/$fixture"
	env -u MEH_RUNTIME -u MEH_RUNTIME_LIB MEH_CACHE_DIR="$tmp/cache" \
		"$compiler" build "$root/tests/concurrency/$fixture.meh" \
		--stdlib "$root/stdlib" --runtime full --static-runtime --static-stdlib -o "$binary"
	if MEHPROCS=2 "$timeout" 20 "$binary" >"$tmp/$fixture.out" 2>&1
	then
		cat "$tmp/$fixture.out" >&2
		fail "$fixture unexpectedly completed"
	fi
	if ! grep -Eq 'deadlock detected' "$tmp/$fixture.out"; then
		cat "$tmp/$fixture.out" >&2
		fail "$fixture did not report a deadlock"
	fi
	if ! grep -Eq "$pattern" "$tmp/$fixture.out"; then
		cat "$tmp/$fixture.out" >&2
		fail "$fixture missing expected diagnostic: $pattern"
	fi
}

run_fixture chan_wait_deadlock 'receiving from a channel'
run_fixture mutex_deadlock 'waiting to lock a mutex'
run_fixture queue_deadlock 'sending to a channel'
run_fixture waitgroup_deadlock 'waiting on a waitgroup'
run_fixture scoped_deadlock 'receiving from a channel'
run_fixture sparse_registry_deadlock '161 coroutine\(s\) blocked'
awk '/^  coroutine [0-9]+ receiving from a channel$/ {print $2}' \
	"$tmp/sparse_registry_deadlock.out" | sort -n >"$tmp/sparse-registry-ids"
{ printf '1\n'; seq 162 321; } | diff - "$tmp/sparse-registry-ids"

echo "deadlock diagnostics: ok"

#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "$0")/../.." && pwd)"
compiler="${MEH:-$root/mehc/mehc}"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/meh-concurrency-scoped-close.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

export MEH_RUNTIME="${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/v0/runtime/meh_runtime.cpp"
export MEH_CACHE_DIR="$tmp/cache"

run_case()
{
	local name="$1"
	local procs="$2"
	local arena="${3:-}"
	local output="$tmp/scoped-$name.out"
	if [[ "$arena" == disabled ]]; then
		if ! MEHPROCS="$procs" MEH_ARENA=0 perl -e 'alarm 30; exec @ARGV' "$compiler" test \
			"$root/tests/concurrency/scoped_close_broadcast.meh" --force \
			>"$output" 2>&1
		then
			cat "$output" >&2
			exit 1
		fi
	else
		if ! MEHPROCS="$procs" perl -e 'alarm 30; exec @ARGV' "$compiler" test \
			"$root/tests/concurrency/scoped_close_broadcast.meh" --force \
			>"$output" 2>&1
		then
			cat "$output" >&2
			exit 1
		fi
	fi
	grep -q 'ok testScopedCloseBroadcast' "$output"
}

run_case default-2 2
run_case default-4 4
run_case no-arena-4 4 disabled

echo "scoped close broadcast: ok"

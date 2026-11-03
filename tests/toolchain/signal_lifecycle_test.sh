#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:-${MEH:-$root/mehc/mehc}}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-signal-lifecycle.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

fail()
{
	echo "signal lifecycle: $*" >&2
	exit 1
}

MEH_CACHE_DIR="$tmp/cache" "$compiler" build --stdlib "$root/stdlib" \
	"$root/tests/toolchain/signal_lifecycle.meh" -o "$tmp/fixture" --force \
	>"$tmp/build.log" 2>&1 || { cat "$tmp/build.log" >&2; fail "build failed"; }

for workers in 1 2; do
	for mode in return exit; do
		output="$tmp/$workers-$mode.out"
		MEHPROCS=$workers MEH_SIGNAL_LIFECYCLE_MODE=$mode \
			perl -e 'alarm 5; exec @ARGV' "$tmp/fixture" >"$output" 2>&1 \
			|| { cat "$output" >&2; fail "$mode hung with $workers worker(s)"; }
		grep -q '^registered$' "$output" \
			|| { cat "$output" >&2; fail "OnSignal did not return in $mode mode"; }
	done
done

echo "signal lifecycle: ok"

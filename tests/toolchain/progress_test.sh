#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "$0")/../.." && pwd)"
compiler="${1:-${MEH:-mehc}}"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/meh-progress.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT HUP INT TERM


MEH_CACHE_DIR="$tmp/cache" "$compiler" build --stdlib "$root/stdlib" "$root/tests/toolchain/progress.meh" \
	-o "$tmp/progress" --force >"$tmp/build.log" 2>&1

"$tmp/progress" >"$tmp/stdout" 2>"$tmp/stderr"

grep -q '^progress-heartbeat$' "$tmp/stderr" || {
	cat "$tmp/stderr" >&2
	echo "progress_test: missing child progress heartbeat" >&2
	exit 1
}

echo "progress reporting: ok"

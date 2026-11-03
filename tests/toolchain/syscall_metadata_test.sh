#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:-${MEH_COMPILER:-$root/mehc/mehc}}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-syscall-metadata.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

fail()
{
	echo "metadata syscall: $*" >&2
	exit 1
}

if ! MEH_CACHE_DIR="$tmp/cache" "$compiler" build "$root/tests/toolchain/syscall_metadata.meh" \
	--stdlib "$root/stdlib" -o "$tmp/metadata" --force >"$tmp/build.log" 2>&1
then
	cat "$tmp/build.log" >&2
	fail "could not build fixture"
fi

if ! (cd "$root" && "$tmp/metadata") >"$tmp/run.log" 2>&1
then
	cat "$tmp/run.log" >&2
	fail "fixture failed"
fi

grep -Fxq 'metadata syscall ok' "$tmp/run.log" || {
	cat "$tmp/run.log" >&2
	fail "fixture output was unexpected"
}

echo "metadata syscall: ok"

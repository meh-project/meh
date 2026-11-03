#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:-${MEH:-$root/mehc/mehc}}
work=$(mktemp -d "${TMPDIR:-/tmp}/meh-function-value-usage.XXXXXX")
trap 'rm -rf "$work"' EXIT HUP INT TERM
fixtures="$root/tests/toolchain/fixtures/function_value_usage"
for mode in used unused default; do
	MEH_CACHE_DIR="$work/cache" "$compiler" check "$fixtures/$mode.meh" --stdlib "$root/stdlib" \
		>"$work/$mode.log" 2>&1 || { cat "$work/$mode.log" >&2; exit 1; }
done
for mode in used default; do
	if grep -q 'unused variable' "$work/$mode.log"; then cat "$work/$mode.log" >&2; exit 1; fi
done
grep -q "unused variable 'callback'" "$work/unused.log"
if MEH_CACHE_DIR="$work/cache" "$compiler" check "$fixtures/moved.meh" --stdlib "$root/stdlib" \
	>"$work/moved.log" 2>&1; then
	echo 'function value usage: moved call was accepted' >&2; exit 1
fi
grep -q "use of moved value 'callback'" "$work/moved.log" \
	|| { cat "$work/moved.log" >&2; exit 1; }
echo 'function-value calls: usage, unused warnings, default declarations and moves passed'

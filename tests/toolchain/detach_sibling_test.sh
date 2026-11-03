#!/bin/sh
set -eu

compiler=$1
stdlib=$2
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-detach-sibling.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

# A class declared in a sibling file of the main module is not loaded by a
# single-file check. The unresolved type must be reported, not degraded to
# Invalid, or the detached-coroutine mutable-capture rule is bypassed.
mkdir -p "$tmp/project"
printf '%s\n' \
	'fn worker(item:DetachedMutableReference) { println("worker") }' \
	'fn main()' \
	'{' \
	'	item = new DetachedMutableReference' \
	'	task = co worker(item)' \
	'	detach(task)' \
	'}' >"$tmp/project/main.meh"
printf '%s\n' 'class DetachedMutableReference { value:int64 }' >"$tmp/project/model.meh"

if MEH_CACHE_DIR="$tmp/cache" "$compiler" check --stdlib "$stdlib" "$tmp/project/main.meh" \
	>"$tmp/check.out" 2>"$tmp/check.err"; then
	cat "$tmp/check.out" "$tmp/check.err" >&2
	echo "detach_sibling_test: unresolved sibling type was accepted" >&2
	exit 1
fi
grep -q "unknown type 'DetachedMutableReference'" "$tmp/check.out" "$tmp/check.err" || {
	cat "$tmp/check.out" "$tmp/check.err" >&2
	echo "detach_sibling_test: missing unknown-type diagnostic" >&2
	exit 1
}

echo "detach_sibling_test: ok"

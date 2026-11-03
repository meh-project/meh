#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: script_defer_bindings_test.sh COMPILER}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
tmp=$(mktemp -d /tmp/meh-script-defer-bindings.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Deferred binding artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
bound=$(command -v gtimeout || command -v timeout)
export MEH_CACHE_DIR="$tmp/cache"
source="$root/tests/script/defer_bindings.meh"
cp "$root/tests/script/defer_bindings.expected" "$tmp/expected"
for backend in '' llvm; do
	if ! MEH_BACKEND="$backend" "$bound" -k 5 300 "$compiler" build "$source" --stdlib "$root/stdlib" --runtime full --static-runtime --static-stdlib --force -o "$tmp/check" > "$tmp/build.log" 2>&1; then cat "$tmp/build.log" >&2; exit 1; fi
	if ! MEH_LEAK=1 MEHPROCS=1 "$bound" -k 2 15 "$tmp/check" > "$tmp/stdout" 2> "$tmp/stderr"; then cat "$tmp/stdout" "$tmp/stderr" >&2; exit 1; fi
	cmp "$tmp/expected" "$tmp/stdout"
	printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' | cmp - "$tmp/stderr"
	printf 'Deferred bindings: %s passed\n' "${backend:-native}"
done
if ! "$bound" -k 2 30 "$compiler" script --stdlib "$root/stdlib" "$source" > "$tmp/stdout" 2> "$tmp/stderr"; then cat "$tmp/stdout" "$tmp/stderr" >&2; exit 1; fi
cmp "$tmp/expected" "$tmp/stdout"
test ! -s "$tmp/stderr"
printf 'Deferred bindings: script passed\n'

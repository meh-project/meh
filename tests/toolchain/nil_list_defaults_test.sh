#!/bin/sh
set -eu
ulimit -c 0
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: nil_list_defaults_test.sh COMPILER}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
tmp=$(mktemp -d /tmp/meh-nil-list-defaults.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Nil list artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
bound=$(command -v gtimeout || command -v timeout)
export MEH_CACHE_DIR="$tmp/cache"
source="$root/tests/toolchain/fixtures/nil_list_defaults/main.meh"
printf 'nil list defaults passed\n' > "$tmp/expected"
printf 'mut Items:[]int64\nfn main() { println("{}", Items[0]) }\n' > "$tmp/index.meh"
for backend in '' llvm; do
	if ! MEH_BACKEND="$backend" "$bound" -k 5 300 "$compiler" build "$source" --stdlib "$root/stdlib" --runtime full --static-runtime --static-stdlib --force -o "$tmp/check" > "$tmp/build.log" 2>&1; then cat "$tmp/build.log" >&2; exit 1; fi
	if ! MEH_LEAK=1 MEHPROCS=1 "$bound" -k 2 15 "$tmp/check" > "$tmp/stdout" 2> "$tmp/stderr"; then cat "$tmp/stdout" "$tmp/stderr" >&2; exit 1; fi
	cmp "$tmp/expected" "$tmp/stdout"
	printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' | cmp - "$tmp/stderr"
	printf 'Nil list defaults: %s passed\n' "${backend:-native}"
	if ! MEH_BACKEND="$backend" "$bound" -k 5 300 "$compiler" build "$root/tests/lang/default_handles.meh" --stdlib "$root/stdlib" --runtime full --static-runtime --static-stdlib --force -o "$tmp/handles" > "$tmp/build.log" 2>&1; then cat "$tmp/build.log" >&2; exit 1; fi
	if ! MEH_LEAK=1 MEHPROCS=1 "$bound" -k 2 15 "$tmp/handles" > "$tmp/stdout" 2> "$tmp/stderr"; then cat "$tmp/stdout" "$tmp/stderr" >&2; exit 1; fi
	printf 'default handles passed\n' | cmp - "$tmp/stdout"
	printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' | cmp - "$tmp/stderr"
	if ! MEH_BACKEND="$backend" "$bound" -k 5 300 "$compiler" build "$tmp/index.meh" --stdlib "$root/stdlib" --runtime full --static-runtime --static-stdlib --force -o "$tmp/index" > "$tmp/build.log" 2>&1; then cat "$tmp/build.log" >&2; exit 1; fi
	if "$bound" -k 2 15 "$tmp/index" > "$tmp/stdout" 2> "$tmp/stderr"; then echo 'nil list indexing unexpectedly succeeded' >&2; exit 1; fi
	grep -Fq 'nil dereference (list index)' "$tmp/stderr" || { cat "$tmp/stderr" >&2; exit 1; }
done
if ! "$bound" -k 2 30 "$compiler" script --stdlib "$root/stdlib" "$source" > "$tmp/stdout" 2> "$tmp/stderr"; then cat "$tmp/stdout" "$tmp/stderr" >&2; exit 1; fi
cmp "$tmp/expected" "$tmp/stdout"
test ! -s "$tmp/stderr"
printf 'Nil list defaults: script passed\n'
if "$bound" -k 2 30 "$compiler" script --stdlib "$root/stdlib" "$tmp/index.meh" > "$tmp/stdout" 2> "$tmp/stderr"; then echo 'script nil list indexing unexpectedly succeeded' >&2; exit 1; fi
grep -Fq 'script index is out of range' "$tmp/stderr" || { cat "$tmp/stderr" >&2; exit 1; }

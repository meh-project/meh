#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: global_any_map_binding_test.sh COMPILER [STDLIB]}
stdlib=${2:-"$root/stdlib"}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
tmp=$(mktemp -d /tmp/meh-global-any-map.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Global any-map artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
timeout=$(command -v gtimeout || command -v timeout)
cp "$root/tests/toolchain/fixtures/global_binding/any_map.meh" "$tmp/main.meh"
export MEH_CACHE_DIR="$tmp/cache"
for backend in native llvm; do
	selection=; if [ "$backend" = llvm ]; then selection=llvm; fi
	printf 'Global any-map execution: %s\n' "$backend"
	if ! MEH_BACKEND="$selection" "$timeout" -k 5 90 "$compiler" build "$tmp/main.meh" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --workers 2 --force -o "$tmp/test" > "$tmp/build.log" 2>&1; then cat "$tmp/build.log" >&2; exit 1; fi
	if [ "$backend" = native ] && grep -Fq 'generating LLVM IR' "$tmp/build.log"; then cat "$tmp/build.log" >&2; exit 1; fi
	status=0
	MEH_LEAK=1 "$timeout" -k 2 20 "$tmp/test" > "$tmp/run.log" 2>&1 || status=$?
	if [ "$status" -ne 0 ] || ! grep -Fq 'global any map binding passed' "$tmp/run.log" || ! grep -q '^meh leak report: 0 object(s) never freed' "$tmp/run.log"; then cat "$tmp/run.log" >&2; printf '%s returned %s\n' "$backend" "$status" >&2; exit 1; fi
	rm "$tmp/test"
done
printf 'Global any-map native/LLVM controls passed\n'

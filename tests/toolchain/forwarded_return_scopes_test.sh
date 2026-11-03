#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: forwarded_return_scopes_test.sh COMPILER FROZEN_STDLIB [CACHE]}
stdlib=${2:?usage: forwarded_return_scopes_test.sh COMPILER FROZEN_STDLIB [CACHE]}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
tmp=$(mktemp -d /tmp/meh-forwarded-scopes.XXXXXX)
cache=${3:-"$tmp/cache"}
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Forwarded-return artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
timeout=$(command -v gtimeout || command -v timeout)
cp "$root/tests/toolchain/stage1_forward_return.meh" "$tmp/main.meh"
printf 'stage1 forwarded returns ok\n' > "$tmp/expected.stdout"
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/expected.stderr"
for backend in ${MEH_FORWARD_BACKENDS:-native llvm}; do
	selection=; linker=--linker=mld
	if [ "$backend" = llvm ]; then selection=llvm; linker=; fi
	if ! MEH_LEAK=0 MEH_BACKEND="$selection" MEH_CACHE_DIR="$cache" "$timeout" -k 5 120 "$compiler" build "$tmp/main.meh" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib $linker --force -o "$tmp/program" > "$tmp/build.log" 2>&1; then cat "$tmp/build.log" >&2; exit 1; fi
	if ! MEH_LEAK=1 "$timeout" -k 2 15 "$tmp/program" > "$tmp/actual.stdout" 2> "$tmp/actual.stderr"; then cat "$tmp/actual.stdout" "$tmp/actual.stderr" >&2; exit 1; fi
	cmp "$tmp/expected.stdout" "$tmp/actual.stdout"
	cmp "$tmp/expected.stderr" "$tmp/actual.stderr"
	rm "$tmp/program"
	printf 'Forwarded returns: %s scopes, managed results, interfaces and defers pass\n' "$backend"
done

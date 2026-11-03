#!/bin/sh
set -eu
compiler=${1:?usage: defer_exit_locals_test.sh COMPILER FROZEN_STDLIB}
stdlib=${2:?frozen standard library required}
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
tmp=$(mktemp -d /tmp/meh-defer-exit.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Deferred local artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
cp "$root/tests/toolchain/fixtures/defer_exit_locals.meh" "$tmp/main.meh"
find "$stdlib" -type f -exec shasum -a 256 {} + > "$tmp/frozen.sha256"
shasum -a 256 "$compiler" "$tmp/main.meh" >> "$tmp/frozen.sha256"
limit=$(command -v gtimeout || command -v timeout)
unset MEH_LEAK MEH_MEMORY_STATS MEH_CORO_STATS MEH_PROFILE_OUTPUT MEH_CORO_TRACE_OUTPUT
for backend in ${MEH_DEFER_EXIT_BACKENDS:-native llvm}; do
 selection=; linker=--linker=mld
 if [ "$backend" = llvm ]; then selection=llvm; linker=; fi
 MEH_BACKEND="$selection" MEH_CACHE_DIR="$tmp/cache" "$limit" -k 5 90 "$compiler" build "$tmp/main.meh" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib $linker -o "$tmp/check" > "$tmp/$backend.build.log" 2>&1 || { cat "$tmp/$backend.build.log" >&2; exit 1; }
 MEH_LEAK=1 "$limit" -k 2 15 "$tmp/check" > "$tmp/$backend.run.log" 2>&1 || { cat "$tmp/$backend.run.log" >&2; exit 1; }
 cat "$tmp/$backend.run.log"
 grep -Fxq 'ok deferred exit locals (61 checks)' "$tmp/$backend.run.log"
 grep -Fxq 'meh leak report: 0 object(s) never freed (0 bytes total)' "$tmp/$backend.run.log"
 rm "$tmp/check"
done
shasum -a 256 -c "$tmp/frozen.sha256" > "$tmp/frozen.verify.log"

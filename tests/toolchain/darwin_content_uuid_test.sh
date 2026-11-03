#!/bin/sh
set -eu
compiler=${1:?usage: darwin_content_uuid_test.sh COMPILER FROZEN_STDLIB}
stdlib=${2:?frozen standard library required}
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
case "$(uname -s):$(uname -m)" in Darwin:arm64|Darwin:aarch64) ;; *) exit 0 ;; esac
tmp=$(mktemp -d /tmp/meh-content-uuid.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Content UUID artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir "$tmp/unit" "$tmp/objects with spaces"
cp "$root/tests/toolchain/fixtures/darwin_content_uuid.meh" "$tmp/unit/main.meh"
for value in 17 23; do
 printf '.text\n.globl _main\n_main:\n mov w0, #%s\n ret\n' "$value" > "$tmp/$value.s"
 /usr/bin/as -arch arm64 "$tmp/$value.s" -o "$tmp/$value.o"
done
cp "$tmp/17.o" "$tmp/objects with spaces/same input.o"
find "$tmp/unit" "$stdlib" -type f -exec shasum -a 256 {} + > "$tmp/frozen.sha256"
shasum -a 256 "$compiler" "$tmp/17.o" "$tmp/23.o" "$tmp/objects with spaces/same input.o" >> "$tmp/frozen.sha256"
limit=$(command -v gtimeout || command -v timeout)
unset MEH_LEAK MEH_MEMORY_STATS MEH_CORO_STATS MEH_PROFILE_OUTPUT MEH_CORO_TRACE_OUTPUT
MEH_BACKEND= MEH_CACHE_DIR="$tmp/cache" "$limit" -k 5 90 "$compiler" build "$tmp/unit" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --linker=mld -o "$tmp/check" > "$tmp/build.log" 2>&1 || { cat "$tmp/build.log" >&2; exit 1; }
MEH_LEAK=1 "$limit" -k 2 20 "$tmp/check" "$tmp/17.o" "$tmp/objects with spaces/same input.o" "$tmp/23.o" > "$tmp/run.log" 2>&1 || { cat "$tmp/run.log" >&2; exit 1; }
cat "$tmp/run.log"
grep -Fxq 'ok Darwin content UUID (4 checks)' "$tmp/run.log"
grep -Fxq 'meh leak report: 0 object(s) never freed (0 bytes total)' "$tmp/run.log"
shasum -a 256 -c "$tmp/frozen.sha256" > "$tmp/frozen.verify.log"

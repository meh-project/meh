#!/bin/sh
set -eu
compiler=${1:?usage: darwin_owned_inputs_test.sh COMPILER FROZEN_STDLIB [native|llvm]}
stdlib=${2:?frozen standard library required}
backend=${3:-native}
case "$backend" in native) selection=; linker=mld; build_limit=90 ;; llvm) selection=llvm; linker=/usr/bin/ld; build_limit=180 ;; *) exit 2 ;; esac
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
case "$(uname -s):$(uname -m)" in Darwin:arm64|Darwin:aarch64) ;; *) exit 0 ;; esac
tmp=$(mktemp -d /tmp/meh-owned-link-inputs.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$tmp"; else printf 'Owned linker input artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir "$tmp/unit" "$tmp/data"
cp "$root/tests/toolchain/fixtures/darwin_owned_inputs.meh" "$tmp/unit/main.meh"
for value in 17 23; do
 printf '.text\n.globl _main\n_main:\n mov w0, #%s\n ret\n' "$value" > "$tmp/$value.s"
 /usr/bin/as -arch arm64 "$tmp/$value.s" -o "$tmp/data/$value.o"
done
cp "$tmp/data/17.o" "$tmp/data/copy.o"
printf '.file 1 "held-debug.meh"\n.text\n.globl _main\n_main:\n.loc 1 1 0\n mov w0, #17\n ret\n' > "$tmp/debug.s"
/usr/bin/as -arch arm64 -g -mmacosx-version-min=15.0 "$tmp/debug.s" -o "$tmp/data/debug.o"
touch -t 202001020304.05 "$tmp/data/debug.o"
find "$tmp/unit" "$stdlib" -type f -exec shasum -a 256 {} + > "$tmp/frozen.sha256"
shasum -a 256 "$compiler" >> "$tmp/frozen.sha256"
limit=$(command -v gtimeout || command -v timeout)
unset MEH_LEAK MEH_MEMORY_STATS MEH_CORO_STATS MEH_PROFILE_OUTPUT MEH_CORO_TRACE_OUTPUT
MEH_BACKEND="$selection" MEH_CACHE_DIR="$tmp/cache" "$limit" -k 5 "$build_limit" "$compiler" build "$tmp/unit" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib --linker "$linker" -o "$tmp/check" > "$tmp/build.log" 2>&1 || { cat "$tmp/build.log" >&2; exit 1; }
MEH_LEAK=1 "$limit" -k 2 20 "$tmp/check" "$tmp/data" > "$tmp/run.log" 2>&1 || { cat "$tmp/run.log" >&2; exit 1; }
cat "$tmp/run.log"
grep -Fxq 'ok Darwin owned inputs (18 checks)' "$tmp/run.log"
grep -Fxq 'meh leak report: 0 object(s) never freed (0 bytes total)' "$tmp/run.log"
shasum -a 256 -c "$tmp/frozen.sha256" > "$tmp/frozen.verify.log"

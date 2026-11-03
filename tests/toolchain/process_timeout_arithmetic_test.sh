#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: process_timeout_arithmetic_test.sh COMPILER [STDLIB]}
stdlib=${2:-"$root/stdlib"}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
timeout=$(command -v gtimeout || command -v timeout)
tmp=$(mktemp -d /tmp/meh-process-timeout-arithmetic.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Process timeout artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir "$tmp/unit"
cp "$root/tests/toolchain/fixtures/process_timeout_arithmetic.meh" "$tmp/unit/main.meh"
printf 'extend class Process\n{\n' > "$tmp/unit/public.meh"
sed -n '/^\tfn waitTimeout(/,/^\t}/p' "$stdlib/process/process.meh" | sed -e 's/clock()/proofClock()/g' -e 's/sleep(/proofSleep(/g' >> "$tmp/unit/public.meh"
printf '}\n' >> "$tmp/unit/public.meh"
# Give the extracted private entry a distinct name so it cannot shadow the
# real runtime helper still referenced by the imported os module.
sed -n '/^fn processWaitTimeout(/,/^}/p; /^fn processStatusTerminal(/,/^}/p' "$stdlib/runtime/process.meh" | sed -e 's/processWaitTimeout(/proofRuntimeWaitTimeout(/g' -e 's/clock()/proofClock()/g' -e 's/sleep(/proofSleep(/g' -e 's/processWaitRaw(/proofWaitRaw(/g' -e 's/processWait(/proofWait(/g' -e 's/processExitStatus(/proofExitStatus(/g' -e 's/processStatusTerminal(/proofStatusTerminal(/g' > "$tmp/unit/runtime.meh"
export MEH_CACHE_DIR="${MEH_PROCESS_CACHE_DIR:-$tmp/cache}"
for backend in ${MEH_PROCESS_BACKENDS:-native llvm}; do
	selection=; linker=--linker=mld; if [ "$backend" = llvm ]; then selection=llvm; linker=; fi
	if ! MEH_BACKEND="$selection" "$timeout" -k 5 90 "$compiler" build "$tmp/unit" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib $linker --workers 2 --force -o "$tmp/test" > "$tmp/build.log" 2>&1; then cat "$tmp/build.log" >&2; exit 1; fi
	if [ "$backend" = native ] && grep -Fq 'generating LLVM IR' "$tmp/build.log"; then cat "$tmp/build.log" >&2; exit 1; fi
	if ! MEH_LEAK=1 "$timeout" -k 2 15 "$tmp/test" > "$tmp/run.log" 2>&1; then cat "$tmp/run.log" >&2; exit 1; fi
	if ! grep -Fxq 'ok process timeout arithmetic (35 checks)' "$tmp/run.log" || ! grep -Fxq 'meh leak report: 0 object(s) never freed (0 bytes total)' "$tmp/run.log"; then cat "$tmp/run.log" >&2; exit 1; fi
	cat "$tmp/run.log"
	rm "$tmp/test"
	printf 'Process timeout arithmetic: %s passed\n' "$backend"
done

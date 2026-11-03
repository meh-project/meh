#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: process_capture_abort_test.sh COMPILER [STDLIB]}
stdlib=${2:-"$root/stdlib"}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
timeout=$(command -v gtimeout || command -v timeout)
tmp=$(mktemp -d /tmp/meh-process-capture-abort.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Capture abort artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir "$tmp/unit"
cp "$root/tests/toolchain/fixtures/process_capture_abort.meh" "$tmp/unit/main.meh"
sed -n '/^fn processCaptureAbort(/,/^}/p' "$stdlib/runtime/process.meh" | sed \
	-e 's/processCaptureAbort(/captureAbortProof(/g' -e 's/syscallClose(/captureClose(/g' \
	-e 's/syscall(/captureSyscall(/g' -e 's/processWaitRaw(/captureWaitRaw(/g' \
	-e 's/processWait(/captureWait(/g' > "$tmp/unit/actual.meh"
export MEH_CACHE_DIR="${MEH_PROCESS_CACHE_DIR:-$tmp/cache}"
for backend in ${MEH_PROCESS_BACKENDS:-native llvm}; do
	selection=; linker=--linker=mld; if [ "$backend" = llvm ]; then selection=llvm; linker=; fi
	if ! MEH_BACKEND="$selection" "$timeout" -k 5 90 "$compiler" build "$tmp/unit" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib $linker --workers 2 --force -o "$tmp/test" > "$tmp/build.log" 2>&1; then cat "$tmp/build.log" >&2; exit 1; fi
	if [ "$backend" = native ] && grep -Fq 'generating LLVM IR' "$tmp/build.log"; then cat "$tmp/build.log" >&2; exit 1; fi
	if ! MEH_LEAK=1 "$timeout" -k 2 15 "$tmp/test" > "$tmp/run.log" 2>&1; then cat "$tmp/run.log" >&2; exit 1; fi
	if ! grep -Fxq 'ok process capture abort (75 checks)' "$tmp/run.log" || ! grep -Fxq 'meh leak report: 0 object(s) never freed (0 bytes total)' "$tmp/run.log"; then cat "$tmp/run.log" >&2; exit 1; fi
	cat "$tmp/run.log"
	rm "$tmp/test"
	printf 'Process capture abort: %s passed\n' "$backend"
done

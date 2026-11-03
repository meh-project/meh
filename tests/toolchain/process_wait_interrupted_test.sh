#!/bin/sh
set -eu
compiler=${1:?usage: process_wait_interrupted_test.sh COMPILER FROZEN_STDLIB [SOURCE_ROOT]}
stdlib=${2:?frozen standard library required}
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
source_root=${3:-$root}
tmp=$(mktemp -d /tmp/meh-process-wait.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Process wait artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir "$tmp/unit"
cp "$root/tests/toolchain/fixtures/process_wait_interrupted.meh" "$tmp/unit/main.meh"
{
 printf '@mod waitproof\n'
 for name in processWaitSyscall processWaitRaw processWaitEvent; do
  sed -n "/^fn $name(/,/^}/p" "$source_root/stdlib/runtime/process.meh" | sed -e 's/syscall(/proofSyscall(/g' -e 's/rawAlloc(/proofAlloc(/g' -e 's/rawFree(/proofFree(/g' -e 's/processWaitSyscall(/proofWaitSyscall(/g' -e 's/processWaitRaw(/proofWaitRaw(/g' -e 's/processWaitEvent(/proofWaitEvent(/g' -e 's/syscallNativeInt(/proofNativeInt(/g' -e '/^fn /i\
@unsafe
'
 done
 sed -n '/^fn syscallNativeInt(/,/^}/p' "$source_root/stdlib/runtime/syscall_os.meh" | sed -e 's/syscallNativeInt(/proofNativeInt(/g'
} > "$tmp/unit/actual.meh"
find "$tmp/unit" "$stdlib" -type f -exec shasum -a 256 {} + > "$tmp/frozen.sha256"
shasum -a 256 "$compiler" >> "$tmp/frozen.sha256"
limit=$(command -v gtimeout || command -v timeout)
unset MEH_LEAK MEH_MEMORY_STATS MEH_CORO_STATS MEH_PROFILE_OUTPUT MEH_CORO_TRACE_OUTPUT
for backend in ${MEH_PROCESS_WAIT_BACKENDS:-native llvm}; do
 selection=; linker=--linker=mld
 if [ "$backend" = llvm ]; then selection=llvm; linker=; fi
 MEH_BACKEND="$selection" MEH_CACHE_DIR="$tmp/cache" "$limit" -k 5 90 "$compiler" build "$tmp/unit" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib $linker -o "$tmp/check" > "$tmp/$backend.build.log" 2>&1 || { cat "$tmp/$backend.build.log" >&2; exit 1; }
 MEH_LEAK=1 "$limit" -k 2 15 "$tmp/check" > "$tmp/$backend.run.log" 2>&1 || { cat "$tmp/$backend.run.log" >&2; exit 1; }
 cat "$tmp/$backend.run.log"
 grep -Fxq 'ok interrupted process waits (56 checks)' "$tmp/$backend.run.log"
 grep -Fxq 'meh leak report: 0 object(s) never freed (0 bytes total)' "$tmp/$backend.run.log"
 rm "$tmp/check"
done
shasum -a 256 -c "$tmp/frozen.sha256" > "$tmp/frozen.verify.log"

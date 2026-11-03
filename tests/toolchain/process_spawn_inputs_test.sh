#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: process_spawn_inputs_test.sh COMPILER [STDLIB]}
stdlib=${2:-"$root/stdlib"}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
timeout=$(command -v gtimeout || command -v timeout)
tmp=$(mktemp -d /tmp/meh-process-spawn-inputs.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Spawn input artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir "$tmp/unit"
cp "$root/tests/toolchain/fixtures/process_spawn_inputs.meh" "$tmp/unit/main.meh"
sed -n '/^fn syscallProcessHasNul(/,/^}/p; /^fn syscallProcessInputError(/,/^}/p; /^fn syscallProcessHasSlash(/,/^}/p; /^fn syscallProcessExecPaths(/,/^}/p; /^fn syscallProcessSpawn(/,/^}/p; /^fn syscallProcessSpawnConfigured(/,/^}/p; /^fn syscallProcessCapturePipe(/,/^}/p; /^fn syscallProcessFdDestination(/,/^}/p; /^fn syscallProcessStatusWriter(/,/^}/p; /^fn syscallProcessDescriptorRangeError(/,/^}/p' "$stdlib/runtime/syscall_process.meh" | sed \
	-e 's/syscallProcessSpawnConfigured(/proofConfiguredSpawn(/g' -e 's/syscallProcessSpawn(/proofSpawn(/g' \
	-e 's/syscallProcessHasNul(/proofProcessHasNul(/g' -e 's/syscallProcessInputError(/proofProcessInputError(/g' \
	-e 's/syscallProcessHasSlash(/proofProcessHasSlash(/g' -e 's/syscallProcessExecPaths(/proofExecPaths(/g' \
	-e 's/paths = proofExecPaths(/paths = inputExecPaths(/g' -e 's/envGet(/inputGetenv(/g' \
	-e 's/syscallProcessVector(/inputVector(/g' -e 's/runtimeEnvironment()/inputEnvironmentSnapshot()/g' \
	-e 's/rawAlloc(/inputAlloc(/g' -e 's/rawFree(/inputFree(/g' \
	-e 's/syscallProcessPipe(/inputPipe(/g' -e 's/syscallDescriptorSetCloseOnExec(/inputCloexec(/g' \
	-e 's/syscallProcessAbort(/inputAbort(/g' -e 's/syscallProcessReadAck(/inputReadAck(/g' \
	-e 's/syscallProcessCapturePipe(/inputCapturePipe(/g' -e 's/syscallProcessFdDestination(/inputFdDestination(/g' \
	-e 's/syscallProcessStatusWriter(/inputStatusWriter(/g' -e 's/syscallProcessDescriptorRangeError(/inputDescriptorRangeError(/g' \
	-e 's/syscallDescriptorDupAtLeast(/inputDupAtLeast(/g' -e 's/syscallNativeInt(/inputNativeInt(/g' \
	-e 's/syscallDescriptorLock(/inputLock(/g' -e 's/syscallDescriptorUnlock(/inputUnlock(/g' \
	-e 's/syscallProcessWriteAck(/inputWriteAck(/g' \
	-e 's/syscallClose(/inputClose(/g' -e 's/syscall(/inputSyscall(/g' \
	-e 's/rawStore64(/inputStore64(/g' -e 's/rawLoad64(/inputLoad64(/g' \
	-e 's/syscallStringData(/inputStringData(/g' -e 's/syscallProcessExec(/inputExec(/g' \
	-e 's/syscallReadInto(/inputReadInto(/g' -e 's/processWait(/inputWait(/g' -e 's/syscallError(/inputSyscallError(/g' \
	-e 's/SyscallFork/ProbeFork/g' -e 's/SyscallClose/ProbeCloseNumber/g' -e 's/SyscallDup2/ProbeDup/g' \
	-e 's/SyscallWrite/ProbeWrite/g' -e 's/SyscallExit/ProbeExit/g' -e 's/SyscallFcntl/ProbeFcntl/g' \
	-e 's/SyscallSetsid/ProbeSetsid/g' -e 's/SyscallSetpgid/ProbeSetpgid/g' -e 's/SyscallChdir/ProbeChdir/g' \
	-e 's/ProcessForkFlags/ProbeForkFlags/g' -e 's/FcntlDupFd/ProbeFcntlDupFd/g' \
	-e 's/ProcessStdoutFd/ProbeStdoutFd/g' -e 's/ProcessStderrFd/ProbeStderrFd/g' \
	-e 's/ProcessExecFailure/ProbeExecFailure/g' > "$tmp/unit/actual.meh"
export MEH_CACHE_DIR="${MEH_PROCESS_CACHE_DIR:-$tmp/cache}"
for backend in ${MEH_PROCESS_BACKENDS:-native llvm}; do
	selection=; linker=--linker=mld; if [ "$backend" = llvm ]; then selection=llvm; linker=; fi
	if ! MEH_BACKEND="$selection" "$timeout" -k 5 90 "$compiler" build "$tmp/unit" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib $linker --workers 2 --force -o "$tmp/test" > "$tmp/build.log" 2>&1; then cat "$tmp/build.log" >&2; exit 1; fi
	if [ "$backend" = native ] && grep -Fq 'generating LLVM IR' "$tmp/build.log"; then cat "$tmp/build.log" >&2; exit 1; fi
	if ! MEH_LEAK=1 "$timeout" -k 2 15 "$tmp/test" > "$tmp/run.log" 2>&1; then cat "$tmp/run.log" >&2; exit 1; fi
	if ! grep -Fxq 'ok raw process input validation (35 checks)' "$tmp/run.log" || ! grep -Fxq 'meh leak report: 0 object(s) never freed (0 bytes total)' "$tmp/run.log"; then cat "$tmp/run.log" >&2; exit 1; fi
	cat "$tmp/run.log"
	rm "$tmp/test"
	printf 'Raw process input validation: %s passed\n' "$backend"
done

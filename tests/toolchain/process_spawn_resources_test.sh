#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: process_spawn_resources_test.sh COMPILER [STDLIB] [SOURCE_STDLIB]}
stdlib=${2:-"$root/stdlib"}
source_stdlib=${3:-"$stdlib"}
tmp=$(mktemp -d /tmp/meh-process-resources.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Process resource artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
timeout=$(command -v gtimeout || command -v timeout)
mkdir "$tmp/unit"
if [ "${MEH_PROCESS_FROZEN_STDLIB:-0}" = 1 ]; then test_stdlib=$stdlib; else cp -R "$stdlib" "$tmp/stdlib"; test_stdlib=$tmp/stdlib; fi
cp "$root/tests/toolchain/fixtures/process_spawn_resources/main.meh" "$tmp/unit/main.meh"
ruby - "$source_stdlib/runtime/syscall_process.meh" "$tmp/unit/actual.meh" <<'RUBY'
def extract(source, name)
 lines = source.lines; first = lines.index { |line| line.match?(/^fn #{Regexp.escape(name)}\(/) }; return nil unless first
 depth = 0; opened = false; result = []
 lines[first..].each do |line|
  result << line; depth += line.count('{') - line.count('}'); opened ||= line.include?('{')
  break if opened && depth == 0
 end
 result.join
end
s = File.read(ARGV[0])
names = %w[syscallProcessSpawn syscallProcessSpawnConfigured syscallProcessAbort syscallProcessReadAck syscallProcessCapturePipe syscallProcessFdDestination syscallProcessStatusWriter syscallProcessDescriptorRangeError syscallProcessWriteAck]
body = names.map { |name| extract(s, name) or abort name }.join("\n")
descriptor = File.read(File.dirname(ARGV[0]) + '/syscall_os.meh')
descriptor += "\n" + File.read(File.dirname(ARGV[0]) + '/syscall_descriptor_control.meh')
%w[syscallNativeInt syscallDescriptorSupported syscallDescriptorDupAtLeast].each do |name|
 body += "\n" + (extract(descriptor, name) or abort name)
end
{
 'syscallProcessSpawnConfigured(' => 'proofConfigured(', 'syscallProcessSpawn(' => 'proofSpawn(',
 'syscallProcessInputError(' => 'resourceInputError(', 'syscallProcessExecPaths(' => 'resourcePaths(',
 'syscallProcessVector(' => 'resourceVector(', 'runtimeEnvironment(' => 'resourceEnvironment(',
 'syscallProcessPipe(' => 'resourcePipe(', 'syscallDescriptorSetCloseOnExec(' => 'resourceCloexec(',
 'syscallClose(' => 'resourceClose(', 'syscallReadInto(' => 'resourceReadInto(', 'syscallError(' => 'resourceSyscallError(', 'processWait(' => 'resourceWait(',
 'processWaitRaw(' => 'resourceWaitRaw(', 'syscallProcessAbort(' => 'proofAbort(',
 'syscallProcessReadAck(' => 'proofReadAck(', 'syscallProcessWriteAck(' => 'proofWriteAck(',
 'syscallProcessCapturePipe(' => 'proofCapturePipe(', 'syscallProcessFdDestination(' => 'proofFdDestination(',
 'syscallProcessStatusWriter(' => 'proofStatusWriter(', 'syscallProcessDescriptorRangeError(' => 'proofDescriptorRangeError(',
 'syscallNativeInt(' => 'proofNativeInt(', 'syscallDescriptorLock(' => 'resourceLock(', 'syscallDescriptorUnlock(' => 'resourceUnlock(',
 'syscallDescriptorDupAtLeast(' => 'proofDupAtLeast(', 'syscallDescriptorSupported(' => 'proofDescriptorSupported(',
 'rawAlloc(' => 'resourceAlloc(', 'rawFree(' => 'resourceRelease(', 'rawLoad64(' => 'resourceLoad(',
 'rawStore64(' => 'resourceStore(', 'syscallStringData(' => 'resourceStringData(', 'syscallProcessExec(' => 'resourceExec(',
 'syscall(' => 'resourceRaw(', 'SyscallFork' => 'ProbeFork', 'SyscallClose' => 'ProbeClose',
 'SyscallDup2' => 'ProbeDup2', 'SyscallWrite' => 'ProbeWrite', 'SyscallExit' => 'ProbeExit',
 'SyscallFcntl' => 'ProbeFcntl', 'SyscallSetsid' => 'ProbeSetsid', 'SyscallSetpgid' => 'ProbeSetpgid',
 'SyscallChdir' => 'ProbeChdir', 'SyscallKill' => 'ProbeKill'
}.each { |from, to| body = body.gsub(from, to) }
File.write(ARGV[1], body + "\n")
RUBY
export MEH_CACHE_DIR="${MEH_PROCESS_CACHE_DIR:-$tmp/cache}"
for backend in ${MEH_PROCESS_BACKENDS:-native llvm}; do
 selection=; linker=--linker=mld
 if [ "$backend" = llvm ]; then selection=llvm; linker=; fi
 if ! MEH_BACKEND="$selection" "$timeout" -k 5 180 "$compiler" build "$tmp/unit" --stdlib "$test_stdlib" --runtime full --static-runtime --static-stdlib $linker --force -o "$tmp/test" > "$tmp/build.log" 2>&1; then cat "$tmp/build.log"; exit 1; fi
 if ! MEH_LEAK=1 "$timeout" -k 2 30 "$tmp/test" > "$tmp/run.log" 2>&1; then cat "$tmp/run.log"; exit 1; fi
 grep -Fxq 'meh leak report: 0 object(s) never freed (0 bytes total)' "$tmp/run.log"
 grep -E '^ok raw process resource cleanup \([0-9]+ checks\)$' "$tmp/run.log"
 rm "$tmp/test"
 printf 'Raw process resource cleanup: %s passed\n' "$backend"
done

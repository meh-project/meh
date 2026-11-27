#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: process_policy_test.sh COMPILER FROZEN_STDLIB [CACHE_DIR]}
stdlib=${2:?usage: process_policy_test.sh COMPILER FROZEN_STDLIB [CACHE_DIR]}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
timeout=$(command -v gtimeout || command -v timeout)
tmp=$(mktemp -d /tmp/meh-process-policy.XXXXXX)
cache=${3:-"$tmp/cache"}
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Process policy artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir "$tmp/unit"
cp "$root/tests/toolchain/fixtures/process_policy.meh" "$tmp/unit/main.meh"
ruby - "$stdlib" "$tmp/unit/actual.meh" <<'RUBY'
stdlib, output = ARGV
parts = []
def extract(source, name)
 lines = source.lines; first = lines.index { |line| line.match?(/^fn #{Regexp.escape(name)}\(/) }; abort name unless first
 depth = 0; opened = false; result = []
 lines[first..].each do |line|
  result << line; depth += line.count('{') - line.count('}'); opened ||= line.include?('{')
  break if opened && depth == 0
 end
 result.join
end
{
 'syscall_os' => %w[syscallNativeInt],
 'syscall_poll' => %w[syscallPollOnce syscallPoll],
 'syscall_process_control' => %w[syscallSignalProcess syscallProcessGroup syscallSetProcessGroup syscallSession],
 'syscall_file_io' => %w[syscallClose],
 'syscall_descriptor_control' => %w[syscallDescriptorSupported syscallDescriptorDupAtLeast syscallDescriptorDupTo syscallDescriptorCloseOnExec syscallDescriptorSetCloseOnExec],
 'syscall_time' => %w[syscallTimeNs nano clock],
 'syscall_host' => %w[syscallHostForegroundGroup syscallHostSetForegroundGroup],
 'process' => %w[processWaitSyscall processWaitRaw processWaitEvent processStatusTerminal processWaitTerminal processWait processExitStatus processCaptureWait],
 'alloc' => %w[allocEnsureLock]
}.each do |file,names|
 source = File.read("#{stdlib}/runtime/#{file}.meh")
 names.each { |name| parts << extract(source,name) }
end
renames = {
 'syscallNativeInt'=>'proofNativeInt', 'syscallClose'=>'proofClose', 'syscallSignalProcess'=>'proofSignal',
 'syscallProcessGroup'=>'proofGroup', 'syscallSetProcessGroup'=>'proofSetGroup', 'syscallSession'=>'proofSession',
 'syscallHostForegroundGroup'=>'proofForeground', 'syscallHostSetForegroundGroup'=>'proofSetForeground',
 'syscallDescriptorSupported'=>'proofDescriptorSupported', 'syscallDescriptorDupAtLeast'=>'proofDup', 'syscallDescriptorDupTo'=>'proofDupTo',
 'syscallDescriptorCloseOnExec'=>'proofCloseOnExec', 'syscallDescriptorSetCloseOnExec'=>'proofSetCloseOnExec',
 'syscallDescriptorLock'=>'policyLock', 'syscallDescriptorUnlock'=>'policyUnlock',
 'syscallPollOnce'=>'proofPollOnce', 'syscallPoll'=>'proofPoll', 'syscallTimeNs'=>'proofTimeNs',
 'nano'=>'proofNano', 'clock'=>'proofClock', 'runtimeMonotonic'=>'policyMono', 'sleep'=>'policySleep',
 'processWaitSyscall'=>'proofWaitSyscall', 'processWaitRaw'=>'proofWaitRaw', 'processWaitEvent'=>'proofWaitEvent', 'processStatusTerminal'=>'proofTerminal',
 'processCaptureWait'=>'proofCaptureWait', 'syscallProcessAbort'=>'policyAbort', 'processWaitTerminal'=>'proofWaitTerminal', 'processWait'=>'proofWait', 'processExitStatus'=>'proofExitStatus',
 'allocEnsureLock'=>'proofEnsureLock', 'allocMap'=>'policyMap', 'allocLock'=>'policyAllocLock',
 'rawAlloc'=>'policyAlloc', 'rawFree'=>'policyFree', 'rawLoad32'=>'policyLoad32', 'rawLoad64'=>'policyLoad64',
 'rawStore32'=>'policyStore32', 'rawStore64'=>'policyStore64', 'syscall'=>'policySyscall', 'syscallError'=>'policyError',
 'SyscallNanosleep'=>'PNanosleep', 'SyscallSelect'=>'PSelect', 'SyscallClockGettime'=>'PClockGettime', 'SyscallGettimeofday'=>'PGettimeofday', 'ClockRealtime'=>'PRealtime', 'ClockMonotonic'=>'PMonotonic',
 'SyscallClose'=>'PClose', 'SyscallKill'=>'PKill', 'SyscallSetpgid'=>'PSetpgid', 'SyscallGetpgid'=>'PGetpgid', 'SyscallGetsid'=>'PGetsid',
 'SyscallPoll'=>'PPoll', 'SyscallPpoll'=>'PPpoll', 'SyscallWait4'=>'PWait4', 'SyscallIoctl'=>'PIoctl',
 'IoctlGetForegroundGroup'=>'PGetForeground', 'IoctlSetForegroundGroup'=>'PSetForeground',
 'SyscallFcntl'=>'PFcntl', 'SyscallChdir'=>'PChdir', 'SyscallDup2'=>'PDup2',
 'FcntlDupFdCloseOnExec'=>'PDupCloexec', 'FcntlDupFd'=>'PDupFd', 'FcntlGetFd'=>'PGetFd', 'FcntlSetFd'=>'PSetFd',
 'FdCloseOnExec'=>'PCloexec'
}
# Poll budget reads the deterministic monotonic millisecond seam; the public
# clock implementation itself is tested separately against the native seam.
body = parts.join("\n").gsub(/\b(?:#{renames.keys.join('|')})\b/) { |name| renames.fetch(name) }
start = body.index('fn proofPoll(')
finish = body.index("\n}\n", start) + 3
body[start...finish] = body[start...finish].gsub('proofClock()', 'policyClock()')
sleep = extract(File.read("#{stdlib}/runtime/syscall_time.meh"),'sleep')
sleep = sleep.gsub(/\b(?:#{renames.keys.join('|')})\b/) { |name| name == 'sleep' ? 'proofSleepDuration' : renames.fetch(name) }.gsub('proofClock()', 'policyClock()')
body += "\n" + sleep
source = File.read("#{stdlib}/process/process.meh")
join = source[/^\tfn join\(.*?^\t\}/m] or abort 'join'
join = join.gsub(/\bStatus\b/,'PolicyStatus').gsub('sleep(', 'policySleep(')
File.write(output,body + "\nextend class PolicyProcess\n{\n#{join}\n}\n")
RUBY
for backend in ${MEH_PROCESS_BACKENDS:-native llvm}; do
 selection=; linker=--linker=mld
 if [ "$backend" = llvm ]; then selection=llvm; linker=; fi
 if ! env -u MEH_LEAK MEH_BACKEND="$selection" MEH_CACHE_DIR="$cache" "$timeout" -k 5 180 "$compiler" build "$tmp/unit" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib $linker --force -o "$tmp/test" > "$tmp/build.log" 2>&1; then cat "$tmp/build.log" >&2; exit 1; fi
 if ! MEH_LEAK=1 "$timeout" -k 2 15 "$tmp/test" > "$tmp/run.log" 2>&1; then cat "$tmp/run.log" >&2; exit 1; fi
 grep -Fxq 'meh leak report: 0 object(s) never freed (0 bytes total)' "$tmp/run.log"
 grep -E '^ok process policy \([0-9]+ checks\)$' "$tmp/run.log"
 rm "$tmp/test"
 printf 'Process policy: %s passed\n' "$backend"
done

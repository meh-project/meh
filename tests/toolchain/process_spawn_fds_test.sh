#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: process_spawn_fds_test.sh COMPILER FROZEN_STDLIB [SOURCE_ROOT] [CACHE_DIR]}
stdlib=${2:?usage: process_spawn_fds_test.sh COMPILER FROZEN_STDLIB [SOURCE_ROOT] [CACHE_DIR]}
source_root=${3:-"$root"}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
case "$source_root" in /*) ;; *) source_root="$PWD/$source_root" ;; esac
timeout=$(command -v gtimeout || command -v timeout)
tmp=$(mktemp -d /tmp/meh-process-spawn-fds.XXXXXX)
cache=${4:-"$tmp/cache"}
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Process FD model artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir "$tmp/unit"
cp "$root/tests/toolchain/fixtures/process_spawn_fds.meh" "$tmp/unit/main.meh"
# Freeze whole actual helper bodies. Replace only OS/raw-memory boundaries and
# platform constants; all descriptor validation/reservation stays production.
ruby - "$source_root" "$tmp/unit/actual.meh" <<'RUBY'
root, output = ARGV
def extract(source, name)
 lines = source.lines
 first = lines.index { |line| line.match?(/^fn #{Regexp.escape(name)}\(/) }
 return nil unless first
 depth = 0; opened = false; result = []
 lines[first..].each do |line|
  result << line; depth += line.count('{') - line.count('}')
  opened ||= line.include?('{')
  break if opened && depth == 0
 end
 result.join
end
process = File.read(root + '/stdlib/runtime/syscall_process.meh')
os = File.read(root + '/stdlib/runtime/syscall_os.meh')
os += "\n" + File.read(root + '/stdlib/runtime/syscall_descriptor_control.meh')
gate = File.read(root + '/stdlib/runtime/descriptor_gate.meh')
omit = %w[syscallProcessVector syscallProcessExec syscallProcessExecPaths syscallProcessHasSlash]
functions = process.scan(/^fn (syscallProcess\w+)\(/).flatten.reject { |name| omit.include?(name) }
parts = functions.map { |name| extract(process, name) or abort "missing #{name}" }
descriptor_functions = %w[syscallNativeInt syscallDescriptorLock syscallDescriptorUnlock syscallDescriptorSupported syscallDescriptorDupAtLeast syscallDescriptorSetCloseOnExec]
descriptor_functions.each do |name|
 fn = extract(name == "syscallDescriptorLock" || name == "syscallDescriptorUnlock" ? gate : os, name)
 parts << fn if fn
end
renames = {
 'syscallProcessSpawn'=>'fdProofSpawn', 'syscallProcessSpawnConfigured'=>'fdProofConfiguredSpawn',
 'syscallProcessPipe'=>'fdPipe', 'syscallProcessVector'=>'fdVector',
 'syscallProcessExec'=>'fdExec', 'syscallProcessExecPaths'=>'fdPaths',
 'runtimeEnvironment'=>'fdEnvironment', 'allocEnsureLock'=>'fdEnsureLock', 'allocLock'=>'fdLockBase',
 'rawAtomicLoad32'=>'fdAtomicLoad32', 'rawAtomicCAS32'=>'fdAtomicCAS32', 'rawCpuRelax'=>'fdRelax', 'rawLoad32'=>'fdLoad32',
 'SyscallPipe2'=>'MPipe2', 'SyscallPipe'=>'MPipe', 'OpenCloseOnExec'=>'MPipeCloexec', 'syscall'=>'fdSyscall',
 'syscallClose'=>'fdClose', 'syscallError'=>'fdError', 'rawAlloc'=>'fdAlloc',
 'rawFree'=>'fdFree', 'rawStore64'=>'fdStore', 'rawLoad64'=>'fdLoad',
 'syscallStringData'=>'fdStringData', 'syscallReadInto'=>'fdRead',
 'processWait'=>'fdWait', 'processWaitRaw'=>'fdWaitRaw',
 'SyscallFork'=>'MFork', 'SyscallClose'=>'MClose', 'SyscallDup2'=>'MDup2',
 'SyscallFcntl'=>'MFcntl', 'SyscallWrite'=>'MWrite', 'SyscallExit'=>'MExit',
 'SyscallSetsid'=>'MSetsid', 'SyscallSetpgid'=>'MSetpgid', 'SyscallChdir'=>'MChdir',
 'SyscallKill'=>'MKill', 'FcntlGetFd'=>'MGetFd', 'FcntlSetFd'=>'MSetFd',
 'FcntlDupFd'=>'MDupFd', 'FcntlDupFdCloseOnExec'=>'MDupCloexec',
 'FdCloseOnExec'=>'MCloseOnExec', 'ProcessForkFlags'=>'MForkFlags',
 'ProcessStdoutFd'=>'MStdout', 'ProcessStderrFd'=>'MStderr', 'ProcessExecFailure'=>'MExecFailure'
}
(functions + descriptor_functions).each { |name| renames[name] ||= name.sub(/^syscall/, 'fdProof') }
text = parts.join("\n\n").gsub(/\b(?:#{renames.keys.join('|')})\b/) { |name| renames.fetch(name) }
constants = process.lines.grep(/^const /).reject { |line| line.match?(/^const (?:#{renames.keys.join('|')})\b/) }.join
File.write(output, constants + text + "\n")
RUBY
run_case() {
 if ! env -u MEH_LEAK "$timeout" -k 2 10 "$tmp/test" "$@" > "$tmp/run.log" 2>&1; then cat "$tmp/run.log" >&2; return 1; fi
 grep -q '^ok process FD model ' "$tmp/run.log" || { cat "$tmp/run.log" >&2; return 1; }
 checks=$((checks + 1))
}
for backend in ${MEH_PROCESS_BACKENDS:-native llvm}; do
 selection=; linker=--linker=mld
 if [ "$backend" = llvm ]; then selection=llvm; linker=; fi
 if ! env -u MEH_LEAK MEH_BACKEND="$selection" MEH_CACHE_DIR="$cache" "$timeout" -k 5 180 "$compiler" build "$tmp/unit" --stdlib "$stdlib" --runtime full --static-runtime --static-stdlib $linker --force -o "$tmp/test" > "$tmp/build.log" 2>&1; then cat "$tmp/build.log" >&2; exit 1; fi
 if [ "$backend" = native ] && grep -Fq 'generating LLVM IR' "$tmp/build.log"; then cat "$tmp/build.log" >&2; exit 1; fi
 checks=0
 for policy in 0 1; do
  for mask in 0 1 2 3 4 5 6 7; do run_case capture "$mask" 12 "$policy"; done
  run_case capture 0 6 "$policy"
 done
 for fault in pipe-1 pipe-2 pipe-3 dup-1 dup-2 dup-flags status-flags fork; do run_case capture-fault 0 6 1 "$fault"; done
 for mode in config-ack-eintr config-ack-short config-map-status config-close-status config-stdout-status config-close-high config-low-hole config-skip-candidate config-inherited-high config-close-above-limit config-status-dup-fault config-status-flags-fault config-status-retry-fault config-parent wide-group wide-stdin wide-stdout wide-stderr wide-source wide-target wide-close max-target negative-stdio negative-source negative-target negative-close; do run_case "$mode"; done
 rm "$tmp/test"
 printf 'Process FD model: %s passed (%s cases, actual full helpers; no product process effects)\n' "$backend" "$checks"
done

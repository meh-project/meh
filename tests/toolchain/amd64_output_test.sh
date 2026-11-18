#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: amd64_output_test.sh COMPILER [STDLIB]}
stdlib=${2:-$root/stdlib}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler";; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib";; esac
work=$(mktemp -d "${TMPDIR:-/tmp}/meh-amd64-output.XXXXXX")
cleanup() { rc=$?; if [ "$rc" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$work"; else printf 'Output artefacts: %s\n' "$work" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
run() { if ! "$@" > "$work/command.log" 2>&1; then cat "$work/command.log" >&2; exit 1; fi; }
fixture="$root/tests/toolchain/fixtures/amd64_output"
providers='runtimeWriteLiteral fmtRender fmtDestinationAnsi runtimeExit Progname
envGetInto runtimeEnvSetInto runtimeEnvUnsetInto envPairInto runtimeEnvironment
leakRegister leakUnregister leakResize nano now clock sleep bytesSlice osLocal localYear localMonth localDay localHour localMinute localSecond localWeekday localYearday syscallDescriptorLock syscallDescriptorUnlock runtimeEmbeddedFilesAddress profileDisable chanNew chanClose chanFree chanSendOwned chanRecvOwned coroChannelTransferAcquire coroChannelTransferRelease'
if [ -n "${AMD64_REFERENCE_COMPILER:-}" ]; then cp "$AMD64_REFERENCE_COMPILER" "$work/reference";
else
 mkdir "$work/project"
 cp "$root"/mehc/*.meh "$work/project/"
 cp -R "$root/mehc/compiler" "$root/mehc/script" "$root/mehc/asm" "$work/project/"
 cp "$root/tests/toolchain/fixtures/amd64_strings/reference.meh" "$work/project/main.meh"
 : > "$work/project/mehkfile"
 run env -u MEH_BACKEND "$compiler" build "$work/project/main.meh" --stdlib "$stdlib" --static-runtime --static-stdlib --force -o "$work/reference"
fi
cp -R "$stdlib" "$work/stdlib"
printf '@mod runtime\n@inc runtime\n' > "$work/runtime.meh"
mkdir "$work/deny"
printf '#!/bin/sh\nprintf "%%s\\n" "$0" >> "$MEH_DENIED_TOOL_LOG"\nexit 97\n' > "$work/deny/blocked"
chmod +x "$work/deny/blocked"
for tool in opt llc llvm-as llvm-link llvm-extract; do ln -s blocked "$work/deny/$tool"; done
export MEH_CACHE_DIR="$work/cache" MEH_DENIED_TOOL_LOG="$work/denied.log" MEH_AMD64_CALLABLE_ABI=checked
produce() { env PATH="$work/deny:$PATH" MEH_BACKEND=amd64-native MEH_AMD64_PIPELINE="$pipeline" "$work/reference" "$work/runtime.meh" "$work/stdlib" "$work/runtime.a" meh_runtime native-runtime-archive; }
native() { env PATH="$work/deny:$PATH" MEH_BACKEND=amd64-native MEH_BACKEND_OBJECT_ONLY=1 MEH_AMD64_PIPELINE="$pipeline" "$compiler" build "${2:-$fixture/main.meh}" --stdlib "$work/stdlib" --target linux/amd64 --runtime full --force -o "$1"; }
driver() {
 # The synthetic stack mover walks C frames as well as generated Meh frames.
 # Custom runners must preserve frame pointers when compiling these callers.
 if [ -n "${AMD64_RAW_RUNNER:-}" ]; then "$AMD64_RAW_RUNNER" "$1" "$2";
 else "${CC:-cc}" -std=c11 -O2 -fno-omit-frame-pointer -Wall -Wextra -Werror -pthread "$2" "$1" -o "$work/check" && "$work/check"; fi
}
link() {
 output=$1; object=$2; probe=$3; shift 3
 run "${AMD64_FREESTANDING_LD:-ld.lld}" -r --wrap=meh_syscall6 --wrap=meh_stack_limit --wrap=meh_tls_stack_limit_get --wrap=meh_tls_stack_limit_set --wrap=meh_tls_alt_stack_get --wrap=meh_tls_coro_get --wrap=mehfn.coroMorestack "$object" "$probe" "$scalar_object" "$work/aes.o" "$archive" "$@" -o "$output"
}
ruby - "$work/stdlib" "$work/driver.c" <<'RUBY'
root,output=ARGV
source=File.read(root+'/runtime/syscall_linux_x86_64.meh')+File.read(root+'/runtime/coro_exec.meh')
fields={'ROOT_OFFSET'=>'CoroExecRootsOffset','EXEC_SIZE'=>'CoroExecSize','CORO_SIZE'=>'CoroDescriptorChannelCleanupOffset','STACK_OFFSET'=>'CoroExecStackOffset','RESERVATION_OFFSET'=>'CoroExecReservationOffset','COMMITTED_OFFSET'=>'CoroExecCommittedOffset','ARENA_OFFSET'=>'CoroExecArenaOffset','USABLE_OFFSET'=>'CoroExecUsableOffset','WRITE_SYSCALL'=>'SyscallWrite','EXIT_SYSCALL'=>'SyscallExit','CLOCK_SYSCALL'=>'SyscallClockGettime','SLEEP_SYSCALL'=>'SyscallNanosleep','MONOTONIC_CLOCK'=>'ClockMonotonic','OPEN_SYSCALL'=>'SyscallOpen','READ_SYSCALL'=>'SyscallRead','CLOSE_SYSCALL'=>'SyscallClose'}
File.open(output,'w') do |f|
 f.puts '#define _POSIX_C_SOURCE 200809L'
 fields.each do |macro,name|
  value=source[/^const #{name}:(?:int|uint)64 = (\d+)$/,1] or abort "missing current platform layout: #{name}"
  f.puts "#define #{macro} #{Integer(value)+(macro=='CORO_SIZE' ? 8 : 0)}"
 end
end
RUBY
cat >> "$work/driver.c" <<'C'
#define OWNED_ROOT_CONTROL 1
#define OWNED_STACK_CONTROL 1
#define MAX_STACK_RESERVE 65536
#define ROOT_RELOCATE_SYMBOL "mehfn.coroRootsRelocate"
#define MORESTACK_SYMBOL "__wrap_mehfn.coroMorestack"
#define STACK_BOUNDS_CHANGED output_stack_bounds
#define meh_stack_limit __wrap_meh_stack_limit
#define meh_tls_stack_limit_get __wrap_meh_tls_stack_limit_get
#define meh_tls_stack_limit_set __wrap_meh_tls_stack_limit_set
#define meh_tls_alt_stack_get __wrap_meh_tls_alt_stack_get
static void output_stack_bounds(void);
C
sed '/^static int64_t expected(/,$d' "$root/tests/toolchain/fixtures/morestack_migration/recursive_policy.c" >> "$work/driver.c"
cat "$fixture/driver.c" "$fixture/faults.inc" "$fixture/arguments.inc" "$fixture/environment.inc" "$fixture/registry.inc" "$fixture/time.inc" "$fixture/bytes.inc" "$fixture/calendar.inc" "$fixture/descriptor_gate.inc" "$fixture/embedded.inc" "$fixture/profile.inc" "$fixture/crypto.inc" "$fixture/records.inc" "$fixture/channels.inc" "$fixture/oom.inc" >> "$work/driver.c"
run "${AMD64_RAW_CLANG:-clang}" --target=x86_64-unknown-linux-gnu -c "$fixture/probe.s" -o "$work/probe.o"
run "${AMD64_RAW_CLANG:-clang}" --target=x86_64-unknown-linux-gnu -c "$work/stdlib/crypto/asm/aes_linux_x86_64.s" -o "$work/aes.o"
printf '#define OUTPUT_AES_DISABLED 1\n' > "$work/aes-disabled.c"; cat "$work/driver.c" >> "$work/aes-disabled.c"
mkdir "$work/scalar"
scalar_object="$work/scalar/output.o"
for pipeline in legacy local registers; do
 # Keep the archive path separate from the producer's diagnostics.
 produce > "$work/provider.txt" 2> "$work/provider.log" || { cat "$work/provider.log"; exit 1; }
 archive=$(sed -n '1p' "$work/provider.txt"); [ -f "$archive" ]
 run native "$scalar_object" "$fixture/scalar_profile/main.meh"
 run native "$work/output.o"
 link "$work/combined.o" "$work/output.o" "$work/probe.o"
 run driver "$work/combined.o" "$work/driver.c"
 printf 'PASS production output, process arguments, ownership, C ABI, partial writes and moving stacks: %s\n' "$pipeline"
 if [ -n "${AMD64_AES_DISABLED_RUNNER:-}" ]; then
  run "$AMD64_AES_DISABLED_RUNNER" "$work/combined.o" "$work/aes-disabled.c"
  printf 'PASS AES-disabled CPU and ownership: %s\n' "$pipeline"
 fi
 run env PATH="$work/deny:$PATH" MEH_BACKEND=amd64-native MEH_BACKEND_OBJECT_ONLY=1 MEH_AMD64_PIPELINE="$pipeline" "$compiler" build "$fixture/shape/main.meh" --stdlib "$work/stdlib" --target linux/amd64 --runtime full --force -o "$work/shape.o"
 run "${AMD64_FREESTANDING_LD:-ld.lld}" -r "$work/shape.o" "$archive" -o "$work/shape-combined.o"
 run driver "$work/shape-combined.o" "$fixture/shape/driver.c"
 printf 'PASS native syntax.Shape execution and ownership: %s\n' "$pipeline"
 run env PATH="$work/deny:$PATH" MEH_BACKEND=amd64-native MEH_BACKEND_OBJECT_ONLY=1 MEH_AMD64_PIPELINE="$pipeline" "$compiler" build "$fixture/environment/main.meh" --stdlib "$work/stdlib" --target linux/amd64 --runtime full --force -o "$work/environment.o"
 run "${AMD64_FREESTANDING_LD:-ld.lld}" -r "$work/environment.o" "$archive" -o "$work/environment-combined.o"
 run driver "$work/environment-combined.o" "$fixture/environment/driver.c"
 printf 'PASS native imported environment wrappers and ownership: %s\n' "$pipeline"
 run driver "$archive" "$fixture/registry/driver.c"
 printf 'PASS native registry concurrency with real TLS: %s\n' "$pipeline"
 for symbol in $providers; do
  case "$symbol" in runtimeWriteLiteral) kind=1;; fmtRender) kind=2;; fmtDestinationAnsi) kind=3;; runtimeExit) kind=4;; Progname) kind=5;; leak*) kind=7;; nano|now|clock|sleep) kind=8;; bytesSlice) kind=9;; osLocal|localYear|localMonth|localDay|localHour|localMinute|localSecond|localWeekday|localYearday) kind=10;; syscallDescriptorLock|syscallDescriptorUnlock) kind=11;; runtimeEmbeddedFilesAddress) kind=12;; profileDisable) kind=13;; chan*|coroChannel*) kind=14;; *) kind=6;; esac
  printf '.text\n.globl __wrap_mehfn.%s\n__wrap_mehfn.%s:\n jmp __real_mehfn.%s\n.section .note.GNU-stack,"",@progbits\n' "$symbol" "$symbol" "$symbol" > "$work/wrapper.s"
  run "${AMD64_RAW_CLANG:-clang}" --target=x86_64-unknown-linux-gnu -c "$work/wrapper.s" -o "$work/wrapper.o"
  link "$work/untagged.o" "$work/output.o" "$work/probe.o" "--wrap=mehfn.$symbol" "$work/wrapper.o"
  printf '#define OUTPUT_BAD_ENTRY %s\n' "$kind" > "$work/contract.c"; cat "$work/driver.c" >> "$work/contract.c"
  run driver "$work/untagged.o" "$work/contract.c"
  printf 'PASS untagged output provider rejection: %s %s\n' "$pipeline" "$symbol"
 done
 printf '.text\n.globl __wrap_mehfn.runtimeExit\n__wrap_mehfn.runtimeExit:\n .byte 0x0f,0x1f,0x84,0x00,0x4d,0x45,0x48,0x31\n ret\n.section .note.GNU-stack,"",@progbits\n' > "$work/wrapper.s"
 run "${AMD64_RAW_CLANG:-clang}" --target=x86_64-unknown-linux-gnu -c "$work/wrapper.s" -o "$work/wrapper.o"
 link "$work/returning.o" "$work/output.o" "$work/probe.o" --wrap=mehfn.runtimeExit "$work/wrapper.o"
 printf '#define OUTPUT_RETURNING_EXIT 1\n' > "$work/contract.c"; cat "$work/driver.c" >> "$work/contract.c"
 run driver "$work/returning.o" "$work/contract.c"
 printf 'PASS returning exit provider traps: %s\n' "$pipeline"
done
# A missing required entry must fail at the final link, before any execution.
for symbol in $providers; do
 link "$work/missing.o" "$work/output.o" "$work/probe.o" "--wrap=mehfn.$symbol"
 rc=0; driver "$work/missing.o" "$work/driver.c" > "$work/missing.log" 2>&1 || rc=$?
 if [ "$rc" != 1 ] || ! grep -E 'undefined symbol:|undefined reference to' "$work/missing.log" > /dev/null || ! grep -F "__wrap_mehfn.$symbol" "$work/missing.log" > /dev/null; then cat "$work/missing.log"; printf 'Missing output provider was accepted\n' >&2; exit 1; fi
 printf 'PASS missing output provider link rejection: %s\n' "$symbol"
done
# Compiler-generated stack helpers must not authorise source-defined aliases.
mkdir "$work/forged"
for declaration in 'extern fn meh_stack_limit() uint64' 'extern fn meh_morestack(reserve:uint64)'; do
 cp "$fixture/scalar_profile/main.meh" "$work/forged/main.meh"
 printf '\n%s\n' "$declaration" >> "$work/forged/main.meh"
 run ruby - "$work/forged/main.meh" "$declaration" <<'RUBY'
path,declaration=ARGV;source=File.read(path)
call=declaration.include?('meh_stack_limit') ? '_ = meh_stack_limit()' : 'meh_morestack(0)'
abort 'missing scalar stop call' unless source.sub!('profileDisable()',call+'; profileDisable()')
File.write(path,source)
RUBY
 printf 'preserve output\n' > "$work/forged.o"; cp "$work/forged.o" "$work/forged.expected"
 if native "$work/forged.o" "$work/forged/main.meh" > "$work/forged.log" 2>&1; then
  printf 'Source declaration gained a generated stack contract\n' >&2; exit 1
 fi
 symbol=${declaration#extern fn }; symbol=${symbol%%(*}
 grep -F "unsupported callback $symbol" "$work/forged.log" > /dev/null || { cat "$work/forged.log"; exit 1; }
 cmp "$work/forged.o" "$work/forged.expected"
 printf 'PASS generated stack helper rejects source declaration: %s\n' "$symbol"
done
# Keep malformed SDK calls analysable, then require native ABI rejection.
mkdir "$work/aes-original"
aes_files='aes_hardware aes_cpu_x86_64 aes_core aes_gcm_core aes_ghash'
for file in $aes_files; do cp "$work/stdlib/crypto/$file.meh" "$work/aes-original/"; done
restore_aes() { for file in $aes_files; do cp "$work/aes-original/$file.meh" "$work/stdlib/crypto/$file.meh"; done; }
while IFS='|' read -r original replacement operation; do
 restore_aes
 run ruby "$fixture/alter_crypto_abi.rb" "$work/stdlib" "$original" "$replacement" "$operation"
 printf 'preserve output\n' > "$work/aes-rejected.o"; cp "$work/aes-rejected.o" "$work/aes-expected.o"
 if native "$work/aes-rejected.o" > "$work/aes-rejected.log" 2>&1; then printf 'Malformed AES ABI was accepted\n' >&2; exit 1; fi
 symbol=${original#extern fn }; symbol=${symbol%%(*}
 grep -F "unsupported callback $symbol" "$work/aes-rejected.log" > /dev/null || { cat "$work/aes-rejected.log"; exit 1; }
 cmp "$work/aes-rejected.o" "$work/aes-expected.o"
done <<'AES_CONTRACTS'
extern fn meh_aes_subbyte(value:int64) int64|extern fn meh_aes_subbyte(value:int64) uint64|subbyte
extern fn meh_aes_subbyte(value:int64) int64|extern fn meh_aes_subbyte(value:int64) int32|subbyte
extern fn meh_aes_encrypt(keys:uint64, rounds:int64, input:uint64, output:uint64)|extern fn meh_aes_encrypt(keys:uint64, rounds:uint64, input:uint64, output:uint64)|rounds:uint64
extern fn meh_aes_encrypt(keys:uint64, rounds:int64, input:uint64, output:uint64)|extern fn meh_aes_encrypt(keys:uint64, rounds:int32, input:uint64, output:uint64)|rounds:int32
extern fn meh_aes_encrypt(keys:uint64, rounds:int64, input:uint64, output:uint64)|extern fn meh_aes_encrypt(keys:uint64, rounds:int64, input:uint64, output:uint64) int64|none
extern fn meh_aes_product(a:uint64, b:uint64, output:uint64)|extern fn meh_aes_product(a:int64, b:uint64, output:uint64)|product:int64
extern fn meh_aes_product(a:uint64, b:uint64, output:uint64)|extern fn meh_aes_product(a:uint32, b:uint64, output:uint64)|product:uint32
extern fn meh_aes_product(a:uint64, b:uint64, output:uint64)|extern fn meh_aes_product(a:uint64, b:uint64, output:uint64) uint64|none
extern fn meh_aes_x86_available() int64|extern fn meh_aes_x86_available() uint64|available
extern fn meh_aes_x86_available() int64|extern fn meh_aes_x86_available() int32|available
AES_CONTRACTS
restore_aes
printf 'PASS AES SDK word ABI rejection and output preservation\n'
# Matching names and a crypto namespace outside the SDK confer no leaf contract.
for symbol in meh_aes_subbyte meh_aes_encrypt meh_aes_product meh_aes_x86_available; do
 case "$symbol" in
  meh_aes_subbyte) declaration='extern fn meh_aes_subbyte(value:int64) int64'; call='ret meh_aes_subbyte(0)';;
  meh_aes_encrypt) declaration='extern fn meh_aes_encrypt(keys:uint64,rounds:int64,input:uint64,output:uint64)'; call='meh_aes_encrypt(0,10,0,0); ret 0';;
  meh_aes_product) declaration='extern fn meh_aes_product(a:uint64,b:uint64,output:uint64)'; call='meh_aes_product(0,0,0); ret 0';;
  *) declaration='extern fn meh_aes_x86_available() int64'; call='ret meh_aes_x86_available()';;
 esac
 printf '@mod crypto\n%s\nfn Forged(n:int64) int64 { if n>0 { ret Forged(n-1) }; %s }\n' "$declaration" "$call" > "$work/forged/main.meh"
 printf 'preserve output\n' > "$work/forged.o"; cp "$work/forged.o" "$work/forged.expected"
 if native "$work/forged.o" "$work/forged/main.meh" > "$work/forged.log" 2>&1; then printf 'Project AES declaration gained an SDK contract\n' >&2; exit 1; fi
 grep -F "unsupported callback $symbol" "$work/forged.log" > /dev/null || { cat "$work/forged.log"; exit 1; }
 cmp "$work/forged.o" "$work/forged.expected"
done
printf 'PASS AES source identity rejection\n'
# Changes to the SDK must fail before an existing provider is replaced.
cp "$archive" "$work/expected.a"
while IFS='|' read -r name file; do
 cp "$work/stdlib/runtime/$file.meh" "$work/original.meh"
 run ruby -e 'p,name=ARGV;s=File.read(p);abort "missing provider" unless s.sub!(/^fn #{name}\(/,"@unsafe fn #{name}(");File.write(p,s)' "$work/stdlib/runtime/$file.meh" "$name"
 if produce > "$work/rejected.log" 2>&1; then printf 'Unsafe output provider was accepted\n' >&2; exit 1; fi
 grep -E 'ordinary (byte-output|declared|output|header/range) signature' "$work/rejected.log" > /dev/null || { cat "$work/rejected.log"; exit 1; }
 cmp "$archive" "$work/expected.a"
 mv "$work/original.meh" "$work/stdlib/runtime/$file.meh"
done <<'PROVIDERS'
runtimeWriteLiteral|syscall_os
fmtRender|fmt
fmtDestinationAnsi|fmt
runtimeExit|traps
Progname|host
envGetInto|env
runtimeEnvSetInto|env
runtimeEnvUnsetInto|env
envPairInto|env
runtimeEnvironment|host
leakRegister|leaks
leakUnregister|leaks
leakResize|leaks
nano|syscall_time
now|syscall_time
clock|syscall_time
sleep|syscall_time
bytesSlice|bytes
osLocal|host
localYear|host
localMonth|host
localDay|host
localHour|host
localMinute|host
localSecond|host
localWeekday|host
localYearday|host
syscallDescriptorLock|descriptor_gate
syscallDescriptorUnlock|descriptor_gate
runtimeEmbeddedFilesAddress|embed
profileDisable|profile
chanNew|chan
chanClose|chan
chanFree|chan
chanSendOwned|chan
chanRecvOwned|chan
coroChannelTransferAcquire|coro_exec
coroChannelTransferRelease|coro_exec
PROVIDERS
# A matching word signature cannot authorise a result derived from a frame.
cp "$work/stdlib/runtime/embed.meh" "$work/embed-original.meh"
run ruby - "$work/stdlib/runtime/embed.meh" <<'RUBY'
path=ARGV[0];source=File.read(path)
abort 'missing embedded query' unless source.sub!('ret rawAddr(runtimeEmbeddedFiles)', 'ret meh_current_fp()')
File.write(path,source)
RUBY
if produce > "$work/rejected.log" 2>&1; then printf 'Frame-derived embedded query was accepted\n' >&2; exit 1; fi
grep -F 'checked callable entries cannot transport raw-word address roles' "$work/rejected.log" > /dev/null || { cat "$work/rejected.log"; exit 1; }
cmp "$archive" "$work/expected.a"
mv "$work/embed-original.meh" "$work/stdlib/runtime/embed.meh"
printf 'PASS embedded query rejects frame-derived results\n'
# Releasing an inherited gate cannot enter an allocator or another callback.
cp "$work/stdlib/runtime/descriptor_gate.meh" "$work/gate-original.meh"
for action in 'clock()' '_ = rawAlloc(1)'; do
 run ruby - "$work/stdlib/runtime/descriptor_gate.meh" "$action" <<'RUBY'
path,action=ARGV
source=File.read(path)
body="\t_ = rawAtomicCAS32(allocLock + 4, 1, 0)"
abort 'missing descriptor release' unless source.sub!(body,"\t#{action}\n"+body)
File.write(path,source)
RUBY
 if produce > "$work/rejected.log" 2>&1; then printf 'Calling descriptor release was accepted\n' >&2; exit 1; fi
 grep -F 'descriptor unlock requires a bounded non-calling automatic void() runtime entry' "$work/rejected.log" > /dev/null || { cat "$work/rejected.log"; exit 1; }
 cmp "$archive" "$work/expected.a"
 cp "$work/gate-original.meh" "$work/stdlib/runtime/descriptor_gate.meh"
done
printf 'PASS descriptor release rejects callbacks and allocation\n'
printf 'preserve output\n' > "$work/rejected.o"; cp "$work/rejected.o" "$work/expected.o"
if (export MEH_AMD64_CALLABLE_ABI=closed; native "$work/rejected.o") > "$work/rejected.log" 2>&1; then printf 'Closed recursive output was accepted\n' >&2; exit 1; fi
grep -F 'recursive calls require runtime stack growth' "$work/rejected.log" > /dev/null || { cat "$work/rejected.log"; exit 1; }
cmp "$work/rejected.o" "$work/expected.o"
printf 'PASS output contracts, closed policy and output preservation\n'
mkdir "$work/channel-reject"
for element in '[]int64' 'chan[int64]'; do
 printf 'fn Reject() { channel=new(chan[%s],1); free(channel) }\n' "$element" > "$work/channel-reject/main.meh"
 if native "$work/rejected.o" "$work/channel-reject/main.meh" > "$work/rejected.log" 2>&1; then printf 'Unsupported channel payload was accepted\n' >&2; exit 1; fi
 grep -F 'native channel payload requires a supported scalar or checked string element' "$work/rejected.log" > /dev/null || { cat "$work/rejected.log"; exit 1; }
 cmp "$work/rejected.o" "$work/expected.o"
done
printf 'PASS unsupported channel payload rejection and output preservation\n'
if [ -n "${AMD64_RAW_OPT:-}" ] && [ -n "${AMD64_RAW_LLC:-}" ]; then
 run "$work/reference" "$fixture/scalar_profile/main.meh" "$work/stdlib" "$work/scalar.ll"
 run "$AMD64_RAW_OPT" --passes=internalize,globaldce,verify --internalize-public-api-list=mehfn.ScalarStopProfiler "$work/scalar.ll" -o "$work/scalar.bc"
 run "$work/reference" "$fixture/main.meh" "$work/stdlib" "$work/consumer.ll" "" source-stdlib
 run "$AMD64_RAW_OPT" --passes=internalize,globaldce,verify --internalize-public-api-list=mehfn.RunOutput,mehfn.OutputValues,mehfn.OutputExit,mehfn.ProcessName,mehfn.ProcessArgs,mehfn.ProcessDrop,mehfn.RunEnvironment,mehfn.RegistryChange,mehfn.RunTime,mehfn.TimeSleep,mehfn.PeakResidentBytes,mehfn.StopProfiler,mehfn.CryptoBlock,mehfn.CryptoSeal,mehfn.CryptoOpen,mehfn.ByteSlice,mehfn.ByteDrop,mehfn.LocalTime,mehfn.LocalTimeDrop,mehfn.LocalTimeField,mehfn.DescriptorGate,mehfn.EmbeddedAddress,mehfn.EmbeddedHold,mehfn.EmbeddedHas,mehfn.EmbeddedDrop,mehfn.RecordFrames,mehfn.RecordName,mehfn.RecordNameRead,mehfn.RecordNames,mehfn.RecordXML,mehfn.ChannelI8,mehfn.ChannelI16,mehfn.ChannelI32,mehfn.ChannelI64,mehfn.ChannelU8,mehfn.ChannelU16,mehfn.ChannelU32,mehfn.ChannelU64,mehfn.ChannelBool,mehfn.ChannelF32,mehfn.ChannelF64,mehfn.ChannelDefaults,mehfn.ChannelWidened "$work/consumer.ll" -o "$work/base.bc"
 sed 's/output\.RunOutput/mehfn.RunOutput/; s/output\.OutputValues/mehfn.OutputValues/; s/output\.OutputExit/mehfn.OutputExit/' "$fixture/probe.s" > "$work/llvm-probe.s"
 run "${AMD64_RAW_CLANG:-clang}" --target=x86_64-unknown-linux-gnu -c "$work/llvm-probe.s" -o "$work/llvm-probe.o"
 printf '#define OUTPUT_LLVM_CONTROL 1\n#define OUTPUT_PREFIX "mehfn."\n' > "$work/llvm.c"; cat "$work/driver.c" >> "$work/llvm.c"
 for level in 0 2; do
  passes=verify; if [ "$level" = 2 ]; then passes='default<O2>,verify'; fi
  run "$AMD64_RAW_OPT" "--passes=$passes" "$work/base.bc" -o "$work/consumer.bc"
  run "$AMD64_RAW_LLC" -O"$level" -filetype=obj -relocation-model=pic "$work/consumer.bc" -o "$work/llvm-consumer.o"
  run "$AMD64_RAW_OPT" "--passes=$passes" "$work/scalar.bc" -o "$work/scalar-optimised.bc"
  scalar_object="$work/llvm-scalar.o"
  run "$AMD64_RAW_LLC" -O"$level" -filetype=obj -relocation-model=pic "$work/scalar-optimised.bc" -o "$scalar_object"
  link "$work/llvm.o" "$work/llvm-consumer.o" "$work/llvm-probe.o"
  run driver "$work/llvm.o" "$work/llvm.c"
  printf 'PASS LLVM O%s caller with production native runtime: output and lifetime\n' "$level"
  if [ -n "${AMD64_AES_DISABLED_RUNNER:-}" ]; then
   printf '#define OUTPUT_AES_DISABLED 1\n' > "$work/llvm-aes-disabled.c"; cat "$work/llvm.c" >> "$work/llvm-aes-disabled.c"
   run "$AMD64_AES_DISABLED_RUNNER" "$work/llvm.o" "$work/llvm-aes-disabled.c"
   printf 'PASS AES-disabled CPU and ownership: LLVM O%s\n' "$level"
  fi
 done
fi
[ ! -s "$work/denied.log" ] || { cat "$work/denied.log"; exit 1; }

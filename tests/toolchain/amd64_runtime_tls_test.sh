#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: amd64_runtime_tls_test.sh COMPILER [STDLIB]}
stdlib=${2:-$root/stdlib}
work=$(mktemp -d "${TMPDIR:-/tmp}/meh-amd64-tls.XXXXXX")
cleanup() {
 result=$?
 if [ "$result" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$work";
 else printf 'TLS artefacts: %s\n' "$work" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
run() { if ! "$@" > "$work/command.log" 2>&1; then cat "$work/command.log" >&2; exit 1; fi; }
fixture="$root/tests/toolchain/fixtures/amd64_runtime_tls"
frames="$root/tests/toolchain/fixtures/morestack_migration"
mkdir "$work/source" "$work/deny"
: > "$work/mehkfile"
cp "$fixture/main.meh" "$work/source/main.meh"
cp -R "$stdlib" "$work/stdlib"
rm -rf "$work/stdlib/runtime"
mkdir "$work/stdlib/runtime"
cp "$fixture/runtime.meh" "$work/stdlib/runtime/runtime.meh"
cp "$frames/context_sp_abi.meh" "$work/stdlib/runtime/context_sp_abi.meh"
cp "$frames/signal_context_abi.meh" "$work/stdlib/runtime/signal_context_abi.meh"
# Preserve the production layout and leaf instruction sequences. No C
# semantic wrappers implement the accessors or adapt their public word ABI.
awk '/^\.text$/ { exit } { print }' "$stdlib/runtime/asm/context_linux_x86_64.s" > "$work/support.s"
for symbol in meh_process_peak_rss strlen meh_native_mutex_lock meh_native_mutex_unlock meh_native_cond_signal meh_native_cond_broadcast meh_native_cond_wait meh_tls_worker_get meh_tls_worker_set meh_tls_coro_get meh_tls_coro_set meh_tls_stack_limit_get meh_tls_stack_limit_set meh_stack_limit meh_native_page_size meh_native_processor_count meh_native_thread_id meh_tls_multiworker_transition meh_arena_assign meh_arena_clear meh_monotonic_ns meh_memmove_bytes meh_memzero_bytes meh_current_fp meh_relocate_address meh_coro_context_sp meh_ctx_prepare meh_uc_sp meh_uc_fp meh_uc_set_sp meh_uc_set_fp meh_uc_set_stack_limit meh_relocate_frame_chain meh_relocate_context meh_coro_bootstrap_address meh_coro_worker_thread_address meh_coro_bootstrap meh_coro_worker_thread_trampoline; do
 awk -v symbol="$symbol" '$0==symbol ":" { found=1; print ".text\n.globl " symbol } found && /^.globl / { exit } found { print } END { if(!found) exit 1 }' "$stdlib/runtime/asm/context_linux_x86_64.s" >> "$work/support.s"
done
cat "$stdlib/runtime/asm/profile_linux_x86_64.s" >> "$work/support.s"
printf "\n.globl control_profile_signal\n.set control_profile_signal,.Lmeh_profile_signal\n" >> "$work/support.s"
cat "$stdlib/runtime/asm/callback_address_linux_x86_64.s" >> "$work/support.s"
cat "$stdlib/runtime/asm/syscall_linux_x86_64.s" >> "$work/support.s"
for kind in native update available; do cat "$stdlib/runtime/asm/crc32_${kind}_linux_x86_64.s" >> "$work/support.s"; done
printf '\n.section .note.GNU-stack,"",@progbits\n' >> "$work/support.s"
run "${AMD64_RAW_CLANG:-clang}" --target=x86_64-unknown-linux-gnu -c "$work/support.s" -o "$work/support.o"
margin=$(sed -n 's/^const stackCheckMargin:int64 = \([0-9][0-9]*\)$/\1/p' "$root/mehc/native_stack_policy.meh")
[ -n "$margin" ] || { printf 'Missing native callback margin\n' >&2; exit 1; }
printf '#define CALLBACK_MARGIN %s\n' "$margin" > "$work/caller.c"
run ruby -e 'source=File.read(ARGV[0]); names={"EXEC_SIZE"=>"Size","STACK_OFFSET"=>"StackOffset","RESERVATION_OFFSET"=>"ReservationOffset","COMMITTED_OFFSET"=>"CommittedOffset","FLAG_OFFSET"=>"ArenaOffset","USABLE_OFFSET"=>"UsableOffset","GUARD_OFFSET"=>"GuardOffset","SCRUB_OFFSET"=>"ScrubOffset"}; File.open(ARGV[1],"a") {|f| names.each {|macro,name| value=source[/^const CoroExec#{name}:int64 = (\d+)$/,1] or abort "missing arena #{name}"; f.puts "#define ARENA_#{macro} #{value}"}}' "$stdlib/runtime/syscall_linux_x86_64.meh" "$work/caller.c"
cat "$fixture/caller.c" "$fixture/profile.c" >> "$work/caller.c"
cat > "$work/deny/blocked" <<'BLOCK'
#!/bin/sh
printf '%s\n' "$0" >> "$MEH_DENIED_TOOL_LOG"
exit 97
BLOCK
chmod +x "$work/deny/blocked"
for tool in opt llc llvm-as llvm-link clang clang++ ld ld.lld; do ln -s blocked "$work/deny/$tool"; done
export MEH_CACHE_DIR="$work/cache" MEH_DENIED_TOOL_LOG="$work/denied.log"
native() { env PATH="$work/deny:$PATH" LLVM_OPT="$work/deny/opt" LLVM_LLC="$work/deny/llc" MEH_BACKEND=amd64-native MEH_BACKEND_OBJECT_ONLY=1 MEH_AMD64_PIPELINE="${pipeline:-legacy}" "$compiler" build "$work/source/main.meh" --stdlib "$work/stdlib" --target linux/amd64 --runtime full --force -o "$1"; }
execute() {
 if [ -n "${AMD64_RAW_RUNNER:-}" ]; then run "$AMD64_RAW_RUNNER" "$1" "$2";
 else run "${CC:-cc}" -std=c11 -O2 -Wall -Wextra -Werror -pthread "$2" "$1" -o "$work/check"; run "$work/check"; fi
}
for mode in scalar raw; do
 cp "$fixture/main.meh" "$work/source/main.meh"
 : > "$work/current.c"
 cp "$fixture/runtime.meh" "$work/stdlib/runtime/runtime.meh"
 if [ "$mode" = raw ]; then cat "$frames/frame_address_runtime.meh" >> "$work/stdlib/runtime/runtime.meh"; cat "$fixture/raw.meh" "$frames/frame_address_calls.meh" >> "$work/source/main.meh"; printf '#define RAW_TLS_CONTROL 1\n' > "$work/current.c"; fi
 cat "$work/caller.c" >> "$work/current.c"
 for pipeline in legacy local registers; do
  run native "$work/tls.o"
  run "${AMD64_FREESTANDING_LD:-ld.lld}" -r "$work/tls.o" "$work/support.o" -o "$work/combined.o"
  execute "$work/combined.o" "$work/current.c"
  printf 'PASS runtime leaf contracts: native %s %s at 2/4/10 threads\n' "$pipeline" "$mode"
 done
done
cp "$fixture/main.meh" "$work/source/main.meh"
reject() {
 printf 'preserve output\n' > "$work/rejected.o"; cp "$work/rejected.o" "$work/expected.o"
 if native "$work/rejected.o" > "$work/rejected.log" 2>&1; then printf 'Unverified runtime leaf contract was accepted\n' >&2; exit 1; fi
 grep -F "${1:-recursive calls require runtime stack growth}" "$work/rejected.log" > /dev/null || { cat "$work/rejected.log" >&2; exit 1; }
 cmp "$work/expected.o" "$work/rejected.o"
}
while IFS='|' read -r original replacement conversion; do
 cp "$fixture/runtime.meh" "$work/stdlib/runtime/runtime.meh"
 run ruby "$fixture/alter_abi.rb" "$work/stdlib/runtime/runtime.meh" "$original" "$replacement" "$conversion"
 reject
done <<'DECLARATIONS'
extern fn strlen(value:uint64) uint64|extern fn strlen(value:uint64) int64
extern fn strlen(value:uint64) uint64|extern fn strlen(value:uint64) uint32
extern fn strlen(value:uint64) uint64|extern fn strlen(value:uint32) uint64|cstring-value
extern fn meh_profile_install(interval:int64) int64|extern fn meh_profile_install(interval:int64) uint64
extern fn meh_profile_install(interval:int64) int64|extern fn meh_profile_install(interval:int32) int64|profile-interval
extern fn meh_profile_disable()|extern fn meh_profile_disable() uint64
extern fn meh_native_mutex_lock(mutex:uint64)|extern fn meh_native_mutex_lock(mutex:uint64) uint64
extern fn meh_native_mutex_unlock(mutex:uint64)|extern fn meh_native_mutex_unlock(mutex:uint64) int64
extern fn meh_native_cond_signal(condition:uint64)|extern fn meh_native_cond_signal(condition:uint64) uint64
extern fn meh_native_cond_broadcast(condition:uint64)|extern fn meh_native_cond_broadcast(condition:uint64) float64
extern fn meh_native_cond_wait(condition:uint64,mutex:uint64)|extern fn meh_native_cond_wait(condition:uint64,mutex:uint64) uint64
extern fn meh_tls_worker_get() uint64|extern fn meh_tls_worker_get() uint32
extern fn meh_tls_worker_get() uint64|extern fn meh_tls_worker_get() float64
extern fn meh_tls_coro_get() uint64|extern fn meh_tls_coro_get() int64
extern fn meh_tls_worker_set(value:uint64)|extern fn meh_tls_worker_set(value:uint64) uint64
extern fn meh_tls_stack_limit_get() uint64|extern fn meh_tls_stack_limit_get() uint32
extern fn meh_tls_stack_limit_get() uint64|extern fn meh_tls_stack_limit_get() float64
extern fn meh_tls_stack_limit_set(value:uint64)|extern fn meh_tls_stack_limit_set(value:uint64) uint64
extern fn meh_ctx_prepare(context:uint64,coro:uint64,top:uint64,entry:uint64,limit:uint64)|extern fn meh_ctx_prepare(context:uint64,coro:uint64,top:uint64,entry:uint64,limit:uint64) uint64
extern fn meh_syscall6(number:uint64,a0:uint64,a1:uint64,a2:uint64,a3:uint64,a4:uint64,a5:uint64) int64|extern fn meh_syscall6(number:uint64,a0:uint64,a1:uint64,a2:uint64,a3:uint64,a4:uint64,a5:uint64) uint64
extern fn meh_syscall6(number:uint64,a0:uint64,a1:uint64,a2:uint64,a3:uint64,a4:uint64,a5:uint64) int64|extern fn meh_syscall6(number:uint64,a0:uint64,a1:uint64,a2:uint64,a3:uint64,a4:uint64,a5:uint64) int32
extern fn meh_runtime_callback_address(index:int64) uint64|extern fn meh_runtime_callback_address(index:int64) uint32
extern fn meh_runtime_callback_address(index:int64) uint64|extern fn meh_runtime_callback_address(index:int64) float64
extern fn meh_runtime_callback_address(index:int64) uint64|extern fn meh_runtime_callback_address(index:uint64) uint64|uint64
extern fn meh_runtime_callback_address(index:int64) uint64|extern fn meh_runtime_callback_address(index:int32) uint64|int32
extern fn meh_process_peak_rss() int64|extern fn meh_process_peak_rss() uint64
extern fn meh_process_peak_rss() int64|extern fn meh_process_peak_rss() int32
extern fn meh_native_page_size() int64|extern fn meh_native_page_size() uint64
extern fn meh_native_processor_count() int64|extern fn meh_native_processor_count() int32
extern fn meh_native_thread_id() uint64|extern fn meh_native_thread_id() int64
extern fn meh_tls_multiworker_transition()|extern fn meh_tls_multiworker_transition() uint64
extern fn meh_arena_assign(exec:uint64,slot:uint64,stride:uint64)|extern fn meh_arena_assign(exec:uint64,slot:uint64,stride:uint64) uint64
extern fn meh_arena_clear(exec:uint64)|extern fn meh_arena_clear(exec:uint64) uint64
extern fn meh_monotonic_ns() uint64|extern fn meh_monotonic_ns() int64
extern fn meh_monotonic_ns() uint64|extern fn meh_monotonic_ns() uint32
extern fn meh_memmove_bytes(destination:uint64,source:uint64,count:uint64)|extern fn meh_memmove_bytes(destination:uint64,source:uint64,count:uint64) uint64
extern fn meh_memzero_bytes(destination:uint64,count:uint64)|extern fn meh_memzero_bytes(destination:uint64,count:uint64) float64
extern fn meh_relocate_frame_chain(copyLo:uint64,fp:uint64,oldTop:uint64,newTop:uint64,delta:int64)|extern fn meh_relocate_frame_chain(copyLo:uint64,fp:uint64,oldTop:uint64,newTop:uint64,delta:int64) uint64
extern fn meh_relocate_frame_chain(copyLo:uint64,fp:uint64,oldTop:uint64,newTop:uint64,delta:int64)|extern fn meh_relocate_frame_chain(copyLo:uint64,fp:uint64,oldTop:uint64,newTop:uint64,delta:uint64)|frame-delta
extern fn meh_relocate_context(context:uint64,oldBase:uint64,oldTop:uint64,delta:int64)|extern fn meh_relocate_context(context:uint64,oldBase:uint64,oldTop:uint64,delta:int64) uint64
extern fn meh_relocate_context(context:uint64,oldBase:uint64,oldTop:uint64,delta:int64)|extern fn meh_relocate_context(context:uint64,oldBase:uint64,oldTop:uint64,delta:uint64)|context-delta
extern fn meh_coro_bootstrap_address() uint64|extern fn meh_coro_bootstrap_address() uint32
extern fn meh_coro_bootstrap_address() uint64|extern fn meh_coro_bootstrap_address() int64
extern fn meh_coro_worker_thread_address() uint64|extern fn meh_coro_worker_thread_address() uint32
extern fn meh_coro_worker_thread_address() uint64|extern fn meh_coro_worker_thread_address() int64
extern fn meh_crc32_ieee_available_native() int64|extern fn meh_crc32_ieee_available_native() uint64|crc-available-result
extern fn meh_crc32_ieee_available_native() int64|extern fn meh_crc32_ieee_available_native() int32|crc-available-result
extern fn meh_crc32_ieee_native(data:uint64,length:int64) int64|extern fn meh_crc32_ieee_native(data:uint64,length:int64) uint64|crc-native-result
extern fn meh_crc32_ieee_native(data:uint64,length:int64) int64|extern fn meh_crc32_ieee_native(data:uint64,length:int64) int32|crc-native-result
extern fn meh_crc32_ieee_native(data:uint64,length:int64) int64|extern fn meh_crc32_ieee_native(data:uint64,length:int32) int64|crc-length
extern fn meh_crc32_ieee_update_native(data:uint64,length:int64,crc:int64) int64|extern fn meh_crc32_ieee_update_native(data:uint64,length:int64,crc:int64) uint64|crc-update-result
extern fn meh_crc32_ieee_update_native(data:uint64,length:int64,crc:int64) int64|extern fn meh_crc32_ieee_update_native(data:uint64,length:int64,crc:uint64) int64|crc-seed
DECLARATIONS
cp "$fixture/main.meh" "$work/source/main.meh"
cat "$fixture/raw.meh" "$frames/frame_address_calls.meh" >> "$work/source/main.meh"
while IFS='|' read -r original replacement conversion; do
 cp "$fixture/runtime.meh" "$work/stdlib/runtime/runtime.meh"
 cat "$frames/frame_address_runtime.meh" >> "$work/stdlib/runtime/runtime.meh"
 run ruby -e 'p,original,replacement,conversion=ARGV; s=File.read(p); abort "missing frame declaration" unless s.sub!(original,replacement); unless conversion.empty?; abort "missing frame delta" unless s.sub!("meh_relocate_address(address,delta)","meh_relocate_address(address,#{conversion}(delta))"); end; File.write(p,s)' "$work/stdlib/runtime/runtime.meh" "$original" "$replacement" "$conversion"
 reject
done <<'FRAMES'
extern fn meh_current_fp() uint64|extern fn meh_current_fp() uint32
extern fn meh_current_fp() uint64|extern fn meh_current_fp() float64
extern fn meh_relocate_address(address:uint64,delta:int64) uint64|extern fn meh_relocate_address(address:uint64,delta:int64) int64
extern fn meh_relocate_address(address:uint64,delta:int64) uint64|extern fn meh_relocate_address(address:uint64,delta:int32) uint64|int32
FRAMES
cp "$fixture/runtime.meh" "$work/stdlib/runtime/runtime.meh"
cp "$fixture/main.meh" "$work/source/main.meh"
for result in uint32 int64; do
 run ruby -e 's=File.read(ARGV[0]); abort "missing context getter ABI" unless s.sub!("context:uint64) uint64","context:uint64) "+ARGV[2]); File.write(ARGV[1],s)' "$frames/context_sp_abi.meh" "$work/stdlib/runtime/context_sp_abi.meh" "$result"
 reject
done
cp "$frames/context_sp_abi.meh" "$work/stdlib/runtime/context_sp_abi.meh"
while IFS='|' read -r original replacement conversion; do
 cp "$frames/signal_context_abi.meh" "$work/stdlib/runtime/signal_context_abi.meh"
 run ruby "$fixture/alter_abi.rb" "$work/stdlib/runtime/signal_context_abi.meh" "$original" "$replacement" "$conversion"
 reject
done <<'SIGNALS'
extern fn meh_uc_sp(context:uint64) uint64|extern fn meh_uc_sp(context:uint64) uint32
extern fn meh_uc_fp(context:uint64) uint64|extern fn meh_uc_fp(context:uint64) int64
extern fn meh_uc_set_sp(context:uint64,sp:uint64)|extern fn meh_uc_set_sp(context:uint64,sp:uint64) uint64
extern fn meh_uc_set_fp(context:uint64,fp:uint64)|extern fn meh_uc_set_fp(context:uint64,fp:uint64) uint64
extern fn meh_uc_set_stack_limit(context:uint64,limit:uint64)|extern fn meh_uc_set_stack_limit(context:uint64,limit:uint64) uint64
SIGNALS
cp "$frames/signal_context_abi.meh" "$work/stdlib/runtime/signal_context_abi.meh"
cp "$frames/context_sp_abi.meh" "$work/stdlib/runtime/context_sp_abi.meh"
cp "$fixture/main.meh" "$work/source/main.meh"
cp "$fixture/runtime.meh" "$work/stdlib/runtime/runtime.meh"
printf '\nextern fn meh_tls_coro_set(value:uint64)\n' >> "$work/stdlib/runtime/runtime.meh"
run ruby -e 'p=ARGV[0]; s=File.read(p); abort "missing coroutine recursion" unless s.sub!("ret ReadCoroutine(n-1,value)","meh_tls_coro_set(value); ret ReadCoroutine(n-1,value)"); File.write(p,s)' "$work/stdlib/runtime/runtime.meh"
reject 'coroutine context calls require the selected runtime bridge and exact word ABI'
cp "$fixture/runtime.meh" "$work/stdlib/runtime/runtime.meh"
printf 'extern fn meh_tls_worker_get() uint64\nfn Worker(n:int64) uint64 { if n<=0 { ret meh_tls_worker_get() }; ret Worker(n-1) }\n' > "$work/source/main.meh"
reject
printf 'extern fn meh_tls_stack_limit_set(value:uint64)\nfn Limit(n:int64,value:uint64) { meh_tls_stack_limit_set(value); if n>0 { Limit(n-1,value) } }\n' > "$work/source/main.meh"
reject
printf 'extern fn meh_syscall6(number:uint64,a0:uint64,a1:uint64,a2:uint64,a3:uint64,a4:uint64,a5:uint64) int64\nfn Kernel(n:int64) int64 { if n<=0 { ret meh_syscall6(0,0,0,0,0,0,0) }; ret Kernel(n-1) }\n' > "$work/source/main.meh"
reject
printf 'extern fn meh_runtime_callback_address(index:int64) uint64\nfn Callback(n:int64,index:int64) uint64 { if n<=0 { ret meh_runtime_callback_address(index) }; ret Callback(n-1,index) }\n' > "$work/source/main.meh"
reject
printf 'extern fn meh_process_peak_rss() int64\nfn PeakRSS(n:int64) int64 { if n<=0 { ret meh_process_peak_rss() }; ret PeakRSS(n-1) }\n' > "$work/source/main.meh"
reject
printf 'extern fn meh_native_page_size() int64\nfn Query(n:int64) int64 { if n<=0 { ret meh_native_page_size() }; ret Query(n-1) }\n' > "$work/source/main.meh"
reject
printf 'extern fn meh_arena_clear(exec:uint64)\nfn ArenaClear(n:int64,exec:uint64) { if n<=0 { meh_arena_clear(exec); ret }; ArenaClear(n-1,exec) }\n' > "$work/source/main.meh"
reject
printf 'extern fn meh_memzero_bytes(destination:uint64,count:uint64)\nfn Zero(n:int64,destination:uint64,count:uint64) { meh_memzero_bytes(destination,count); if n>0 { Zero(n-1,destination,count) } }\n' > "$work/source/main.meh"
reject
printf 'extern fn meh_current_fp() uint64\nfn Frame(n:int64) uint64 { value=uint64(meh_current_fp()); if n<=0 { ret value }; ret Frame(n-1) }\n' > "$work/source/main.meh"
reject
printf 'extern fn meh_coro_context_sp(context:uint64) uint64\nfn Context(n:int64,context:uint64) uint64 { if n<=0 { ret meh_coro_context_sp(context) }; ret Context(n-1,context) }\n' > "$work/source/main.meh"
reject
printf 'extern fn meh_ctx_prepare(context:uint64,coro:uint64,top:uint64,entry:uint64,limit:uint64)\nfn Prepare(n:int64,context:uint64) { meh_ctx_prepare(context,0,0,0,0); if n>0 { Prepare(n-1,context) } }\n' > "$work/source/main.meh"
reject
printf 'extern fn meh_relocate_address(address:uint64,delta:int64) uint64\nfn Relocate(n:int64,address:uint64) uint64 { value=uint64(meh_relocate_address(address,8)); if n<=0 { ret value }; ret Relocate(n-1,address) }\n' > "$work/source/main.meh"
reject
printf 'extern fn meh_relocate_frame_chain(copyLo:uint64,fp:uint64,oldTop:uint64,newTop:uint64,delta:int64)\nfn Frames(n:int64) { if n<=0 { meh_relocate_frame_chain(0,0,0,0,0); ret }; Frames(n-1) }\n' > "$work/source/main.meh"
reject
printf 'extern fn meh_relocate_context(context:uint64,oldBase:uint64,oldTop:uint64,delta:int64)\nfn ContextMove(n:int64) { if n<=0 { meh_relocate_context(0,0,0,0); ret }; ContextMove(n-1) }\n' > "$work/source/main.meh"
reject
for symbol in meh_uc_sp meh_uc_fp; do
 printf 'extern fn %s(context:uint64) uint64\nfn Signal(n:int64,context:uint64) uint64 { if n<=0 { ret %s(context) }; ret Signal(n-1,context) }\n' "$symbol" "$symbol" > "$work/source/main.meh"
 reject
done
for symbol in meh_uc_set_sp meh_uc_set_fp meh_uc_set_stack_limit; do
 printf 'extern fn %s(context:uint64,value:uint64)\nfn Signal(n:int64,context:uint64) { %s(context,0); if n>0 { Signal(n-1,context) } }\n' "$symbol" "$symbol" > "$work/source/main.meh"
 reject
done
for symbol in meh_coro_bootstrap_address meh_coro_worker_thread_address; do
 printf 'extern fn %s() uint64\nfn Entry(n:int64) uint64 { if n<=0 { ret %s() }; ret Entry(n-1) }\n' "$symbol" "$symbol" > "$work/source/main.meh"
 reject
done
printf 'extern fn meh_crc32_ieee_available_native() int64\nfn Crc(n:int64) int64 { if n<=0 { ret meh_crc32_ieee_available_native() }; ret Crc(n-1) }\n' > "$work/source/main.meh"
reject
printf 'extern fn meh_crc32_ieee_native(data:uint64,length:int64) int64\nfn Crc(n:int64) int64 { if n<=0 { ret meh_crc32_ieee_native(0,0) }; ret Crc(n-1) }\n' > "$work/source/main.meh"
reject
printf 'extern fn meh_crc32_ieee_update_native(data:uint64,length:int64,crc:int64) int64\nfn Crc(n:int64) int64 { if n<=0 { ret meh_crc32_ieee_update_native(0,0,0) }; ret Crc(n-1) }\n' > "$work/source/main.meh"
reject
for symbol in meh_native_mutex_lock meh_native_mutex_unlock meh_native_cond_signal meh_native_cond_broadcast; do
 printf 'extern fn %s(value:uint64)\nfn Sync(n:int64) { if n<=0 { %s(0); ret }; Sync(n-1) }\n' "$symbol" "$symbol" > "$work/source/main.meh"
 reject
done
printf 'extern fn meh_native_cond_wait(condition:uint64,mutex:uint64)\nfn Sync(n:int64) { if n<=0 { meh_native_cond_wait(0,0); ret }; Sync(n-1) }\n' > "$work/source/main.meh"
reject
printf 'extern fn meh_profile_install(interval:int64) int64\nfn Profile(n:int64) int64 { if n<=0 { ret meh_profile_install(0) }; ret Profile(n-1) }\n' > "$work/source/main.meh"
reject
printf 'extern fn meh_profile_disable()\nfn Profile(n:int64) { if n<=0 { meh_profile_disable(); ret }; Profile(n-1) }\n' > "$work/source/main.meh"
reject
printf 'extern fn strlen(value:uint64) uint64\nfn Length(n:int64,value:uint64) uint64 { if n<=0 { ret strlen(value) }; ret Length(n-1,value) }\n' > "$work/source/main.meh"
reject
cp "$fixture/main.meh" "$work/source/main.meh"
# Freestanding references cannot import the reserved runtime module. Flatten
# only its module boundary; retain every source body and direct TLS call.
mkdir "$work/reference"
cat "$fixture/runtime.meh" "$frames/context_sp_abi.meh" "$frames/signal_context_abi.meh" "$frames/frame_address_runtime.meh" > "$work/reference/runtime.meh"
cat "$fixture/raw.meh" "$frames/frame_address_calls.meh" > "$work/reference/raw.meh"
run ruby -e 'runtime=File.read(ARGV[0]).gsub(/^@mod runtime\n/,""); caller=(File.read(ARGV[1])+File.read(ARGV[2])).sub("@mod tls\n","").sub("@inc runtime\n","").gsub("runtime.Read","Read"); File.write(ARGV[3],runtime+caller)' "$work/reference/runtime.meh" "$fixture/main.meh" "$work/reference/raw.meh" "$work/reference/main.meh"
if [ -n "${MEH_TEST_LLVM_COMPILER:-}" ]; then
	run env MEH_BACKEND=llvm "$MEH_TEST_LLVM_COMPILER" emit-ir "$work/reference/main.meh" --stdlib "$stdlib" --freestanding --runtime none --target linux/amd64 --force -o "$work/control.ll"
	run "${AMD64_RAW_OPT:-opt}" --passes=internalize,globaldce,verify --internalize-public-api-list=mehfn.Length,mehfn.Profile,mehfn.Sync,mehfn.Worker,mehfn.Coroutine,mehfn.Entry,mehfn.Crc,mehfn.CrcAvailable,mehfn.Context,mehfn.Signal,mehfn.SignalWrite,mehfn.SignalLimit,mehfn.Prepare,mehfn.Frames,mehfn.ContextMove,mehfn.StackLimit,mehfn.Kernel,mehfn.RawWorker,mehfn.Callback,mehfn.Query,mehfn.PeakRSS,mehfn.ArenaAssign,mehfn.ArenaClear,mehfn.Clock,mehfn.Memory,mehfn.RawFrame,mehfn.Relocate "$work/control.ll" -o "$work/control.bc"
	printf '#define TLS_PREFIX "mehfn."\n#define RAW_TLS_CONTROL 1\n' > "$work/reference.c"
	cat "$work/caller.c" >> "$work/reference.c"
	for level in 0 2; do
	 passes=verify; if [ "$level" = 2 ]; then passes='default<O2>,verify'; fi
	 run "${AMD64_RAW_OPT:-opt}" "--passes=$passes" "$work/control.bc" -o "$work/optimised.bc"
	 run "${AMD64_RAW_LLC:-llc}" -O"$level" -filetype=obj -relocation-model=pic "$work/optimised.bc" -o "$work/reference.o"
	 run "${AMD64_FREESTANDING_LD:-ld.lld}" -r "$work/reference.o" "$work/support.o" -o "$work/combined.o"
	 execute "$work/combined.o" "$work/reference.c"
	 printf 'PASS runtime leaf contracts: LLVM O%s at 2/4/10 threads\n' "$level"
	done
fi
[ ! -s "$work/denied.log" ] || { cat "$work/denied.log" >&2; exit 1; }

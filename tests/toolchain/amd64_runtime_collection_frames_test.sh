#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: amd64_runtime_collection_frames_test.sh COMPILER [STDLIB]}
stdlib=${2:-$root/stdlib}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler";; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib";; esac
work=$(mktemp -d "${TMPDIR:-/tmp}/meh-collection-frames.XXXXXX")
cleanup() {
 result=$?
 if [ "$result" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$work";
 else printf 'Collection frame artefacts: %s\n' "$work" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
run() { if ! "$@" > "$work/command.log" 2>&1; then cat "$work/command.log" >&2; exit 1; fi; }
fixture="$root/tests/toolchain/fixtures/morestack_migration"
mkdir "$work/source" "$work/deny"
: > "$work/mehkfile"
printf 'fn main() { values=map[int64]int64{7:11}; values[7]=22 }\n' > "$work/source/main.meh"
export MEH_CACHE_DIR="$work/cache" MEH_DENIED_TOOL_LOG="$work/denied.log"
run env MEH_BACKEND=llvm "$compiler" emit-ir "$work/source/main.meh" --stdlib "$stdlib" --target linux/amd64 --runtime full --shared-runtime embedded --static-runtime --static-stdlib -O debug --force -o "$work/full.ll"
run ruby "$fixture/native_roots.rb" "$stdlib" "$work"
run ruby -e 's=File.read(ARGV[0]); marker="static int64_t expected("; abort "missing policy boundary" unless s.include?(marker); policy=s.split(marker,2)[0]; abort "missing poison byte" unless policy.sub!("0xA5","0x5A"); abort "missing retired-stack cleanup" unless policy.sub!("free(active);","retired_stacks[migrations]=active;"); abort "missing headroom" unless policy.sub!("limit = moved - 2048;","limit = moved - reserve - 2048;"); File.write(ARGV[3],File.read(ARGV[1])+"static void *retired_stacks[128];\n"+policy+File.read(ARGV[2]))' "$fixture/recursive_policy.c" "$work/root_layout.h" "$fixture/collection_policy.inc" "$work/driver.c"
printf '#define COLLECTION_LLVM 1\n' > "$work/reference.c"
cat "$work/driver.c" >> "$work/reference.c"
cp "$fixture/collection_probe.s" "$work/support.s"
for symbol in meh_morestack meh_relocate_address meh_current_fp; do
 awk -v symbol="$symbol" '$0==symbol ":" { found=1; print ".text\n.globl " symbol } found && /^.globl / { exit } found { print } END { if(!found) exit 1 }' "$stdlib/runtime/asm/context_linux_x86_64.s" >> "$work/support.s"
done
printf '\n.section .note.GNU-stack,"",@progbits\n' >> "$work/support.s"
run "${AMD64_RAW_CLANG:-clang}" --target=x86_64-unknown-linux-gnu -c "$work/support.s" -o "$work/support.o"
sed 's/jmp rootabi.RootPush/ret/' "$work/support.s" > "$work/no-roots.s"
run "${AMD64_RAW_CLANG:-clang}" --target=x86_64-unknown-linux-gnu -c "$work/no-roots.s" -o "$work/no-roots.o"
cat > "$work/deny/blocked" <<'BLOCK'
#!/bin/sh
printf '%s\n' "$0" >> "$MEH_DENIED_TOOL_LOG"
exit 97
BLOCK
chmod +x "$work/deny/blocked"
for tool in opt llc llvm-as llvm-link clang clang++ ld ld.lld; do ln -s blocked "$work/deny/$tool"; done
native_command() { env PATH="$work/deny:$PATH" LLVM_OPT="$work/deny/opt" LLVM_LLC="$work/deny/llc" LLVM_AS="$work/deny/llvm-as" LLVM_LINK="$work/deny/llvm-link" MEH_BACKEND=amd64-native MEH_BACKEND_OBJECT_ONLY=1 MEH_AMD64_PIPELINE="${pipeline:-legacy}" "$compiler" "$@"; }
native() { run native_command "$@"; }
native build "$work/rootabi/main.meh" --stdlib "$stdlib" --target linux/amd64 --runtime full --force -o "$work/rootabi.o"
execute() {
 if [ -n "${AMD64_RAW_RUNNER:-}" ]; then "$AMD64_RAW_RUNNER" "$1" "$2";
 else "${CC:-cc}" -std=c11 -O2 -Wall -Wextra -Werror "$2" "$1" -o "$work/check" && "$work/check"; fi
}
expect_missing() {
 result=0; execute "$1" "$2" > "$work/negative.log" 2>&1 || result=$?
 # Fifteen cases depend on moved slots. The four false/absent-key ABI
 # controls remain valid when those registrations are removed.
 failures=$(grep -c 'collection frame .*wrong result after moves=1' "$work/negative.log" || true)
 if [ "$result" != 1 ] || [ "$failures" != 15 ]; then cat "$work/negative.log" >&2; printf 'Missing collection roots were not detected\n' >&2; exit 1; fi
}
entries=mehfn.hashBytes,mehfn.mapHash,mehfn.mapKeysEqual,mehfn.mapSet,mehfn.mapGet,mehfn.mapDelete,mehfn.mapIter,mehfn.setHash,mehfn.setKeysEqual,mehfn.setAdd,mehfn.setHas,mehfn.setDelete,mehfn.setIter
for mode in full omit-registration; do
 run ruby "$fixture/map_runtime_ir.rb" "$work/full.ll" "$work/collection-$mode.ll" "$mode" collections
 run "${LLVM_OPT:-opt}" --passes=internalize,globaldce,verify "--internalize-public-api-list=$entries" "$work/collection-$mode.ll" -o "$work/base.bc"
 for level in 0 2; do
  passes=verify; if [ "$level" = 2 ]; then passes='default<O2>,verify'; fi
  run "${LLVM_OPT:-opt}" "--passes=$passes" "$work/base.bc" -o "$work/optimised.bc"
  run "${LLVM_LLC:-llc}" -O"$level" -filetype=obj -relocation-model=pic "$work/optimised.bc" -o "$work/collection.o"
  run "${AMD64_FREESTANDING_LD:-ld.lld}" -r "$work/collection.o" "$work/rootabi.o" "$work/support.o" -o "$work/combined.o"
  if [ "$mode" = full ]; then run execute "$work/combined.o" "$work/reference.c"; printf 'PASS collection entry migration: LLVM O%s\n' "$level";
  else expect_missing "$work/combined.o" "$work/reference.c"; fi
 done
done
version=$("$compiler" --version)

# A raw helper can execute on the emergency stack while the suspended
# coroutine remains current. Preserve its chain across publication of the
# new limit, without registering or later popping an unrelated host frame.
mkdir "$work/emergency"
cp "$fixture/emergency_roots.meh" "$work/emergency/main.meh"
cat "$work/root_layout.h" "$fixture/emergency_roots.c" > "$work/emergency-driver.c"
for pipeline in legacy local registers; do
 native build "$work/emergency/main.meh" --stdlib "$stdlib" --target linux/amd64 --runtime full --force -o "$work/emergency.o"
 run "${AMD64_FREESTANDING_LD:-ld.lld}" -r "$work/emergency.o" "$work/rootabi.o" -o "$work/emergency-combined.o"
 run execute "$work/emergency-combined.o" "$work/emergency-driver.c"
 printf 'PASS emergency raw root scope: native %s\n' "$pipeline"
done

# Reuse the same real migration and retired-stack poison for raw operand
# evaluation. The address is staged before the offset/value calls migrate;
# the address-looking integer payload must retain its original numeric value.
mkdir "$work/raw-operands"
cp "$fixture/raw_operands.meh" "$work/raw-operands/main.meh"
run ruby -e 'source=File.read(ARGV[0]); marker="static int64_t expected("; abort "missing policy boundary" unless source.include?(marker); policy=source.split(marker,2)[0]; abort "missing poison byte" unless policy.sub!("0xA5","0x5A"); abort "missing retired-stack cleanup" unless policy.sub!("free(active);","retired_stacks[migrations]=active;"); File.write(ARGV[3],File.read(ARGV[1])+"static void *retired_stacks[128];\n"+policy+File.read(ARGV[2]))' "$fixture/recursive_policy.c" "$work/root_layout.h" "$fixture/raw_operands_policy.inc" "$work/raw-operands.c"
run ruby -e 'source=File.read(ARGV[0]); marker=".text\n.globl mapGrow"; abort "missing support boundary" unless source.include?(marker); File.write(ARGV[1],source.split(marker,2)[0])' "$work/support.s" "$work/raw-operands.s"
# Preserve the scalar return word without registering it as an address.
cat >> "$work/raw-operands.s" <<'ASM'
.text
.globl migrateRaw
migrateRaw:
 push %rbp
 mov %rsp,%rbp
 push %rdi
 sub $8,%rsp
 mov $1024,%edi
 call meh_morestack
 mov -8(%rbp),%rax
 mov %rbp,%rsp
 pop %rbp
 ret
.globl mehfn.strRetain
mehfn.strRetain:
 push %rbp
 mov %rsp,%rbp
 call raw_retain_check
 cmpq $0,raw_owner_moves(%rip)
 je 1f
 xor %edi,%edi
 call migrateRaw
1:
 mov %rbp,%rsp
 pop %rbp
 ret
.globl mehfn.strRelease
mehfn.strRelease:
 push %rbp
 mov %rsp,%rbp
 call raw_release_check
 cmpq $0,raw_owner_moves(%rip)
 je 1f
 xor %edi,%edi
 call migrateRaw
1:
 mov %rbp,%rsp
 pop %rbp
 ret
ASM
# The production migration assembly follows the collection bridges in support.s.
for symbol in meh_morestack meh_relocate_address meh_current_fp; do
 awk -v symbol="$symbol" '$0==symbol ":" { found=1; print ".text\n.globl " symbol } found && /^.globl / { exit } found { print } END { if(!found) exit 1 }' "$stdlib/runtime/asm/context_linux_x86_64.s" >> "$work/raw-operands.s"
done
printf '\n.section .note.GNU-stack,"",@progbits\n' >> "$work/raw-operands.s"
run "${AMD64_RAW_CLANG:-clang}" --target=x86_64-unknown-linux-gnu -c "$work/raw-operands.s" -o "$work/raw-operands-support.o"
sed 's/jmp rootabi.RootPush/ret/' "$work/raw-operands.s" > "$work/raw-operands-no-roots.s"
run "${AMD64_RAW_CLANG:-clang}" --target=x86_64-unknown-linux-gnu -c "$work/raw-operands-no-roots.s" -o "$work/raw-operands-no-roots.o"
for pipeline in legacy local registers; do
 native build "$work/raw-operands/main.meh" --stdlib "$stdlib" --target linux/amd64 --runtime full --force -o "$work/rawOperands.o"
 for mode in full no-roots; do
  support="$work/raw-operands-support.o"; if [ "$mode" = no-roots ]; then support="$work/raw-operands-no-roots.o"; fi
  run "${AMD64_FREESTANDING_LD:-ld.lld}" -r "$work/rawOperands.o" "$work/rootabi.o" "$support" -o "$work/raw-operands-combined.o"
  if [ "$mode" = full ]; then run execute "$work/raw-operands-combined.o" "$work/raw-operands.c";
  else
   result=0; execute "$work/raw-operands-combined.o" "$work/raw-operands.c" > "$work/raw-operands-negative.log" 2>&1 || result=$?
   failures=$(grep -c 'raw operand .*wrong result after moves=' "$work/raw-operands-negative.log" || true)
   scalars=$(grep -c 'raw operand [0-4]: wrong result after moves=1' "$work/raw-operands-negative.log" || true)
   numeric=$(grep -Ec 'raw operand (9|10|11|15|23|25|27|31|40|49|50): wrong result' "$work/raw-operands-negative.log" || true)
   if [ "$result" != 1 ] || [ "$failures" != 40 ] || [ "$scalars" != 5 ] || [ "$numeric" != 0 ]; then cat "$work/raw-operands-negative.log" >&2; printf 'Missing raw operand roots were not detected\n' >&2; exit 1; fi
  fi
 done
 printf 'PASS raw operand migration: native %s\n' "$pipeline"
done
run env MEH_BACKEND=llvm "$compiler" emit-ir "$work/raw-operands/main.meh" --stdlib "$stdlib" --target linux/amd64 --runtime full --shared-runtime embedded --static-runtime --static-stdlib -O debug --force -o "$work/raw-operands-original.ll"
# LLVM does not yet track local raw-pointer provenance. Its reference
# controls retain the seven staged operand cases; alias cases are native-only.
printf '#define RAW_OPERAND_PREFIX "mehfn."\n#define RAW_OPERAND_POINTER_ALIASES 0\n' > "$work/raw-operands-reference.c"
cat "$work/raw-operands.c" >> "$work/raw-operands-reference.c"
for mode in full omit-registration; do
 run ruby "$fixture/map_runtime_ir.rb" "$work/raw-operands-original.ll" "$work/raw-operands-$mode.ll" "$mode" raw-operands
 run "${LLVM_OPT:-opt}" --passes=internalize,globaldce,verify --internalize-public-api-list=mehfn.Load,mehfn.Store,mehfn.TypedLoad,mehfn.TypedStore,mehfn.AtomicAdd,mehfn.ReferenceLoad,mehfn.ReferenceStore "$work/raw-operands-$mode.ll" -o "$work/raw-operands.bc"
 for level in 0 2; do
  passes=verify; if [ "$level" = 2 ]; then passes='default<O2>,verify'; fi
  run "${LLVM_OPT:-opt}" "--passes=$passes" "$work/raw-operands.bc" -o "$work/raw-operands-optimised.bc"
  run "${LLVM_LLC:-llc}" -O"$level" -filetype=obj -relocation-model=pic "$work/raw-operands-optimised.bc" -o "$work/raw-operands-reference.o"
  run "${AMD64_FREESTANDING_LD:-ld.lld}" -r "$work/raw-operands-reference.o" "$work/rootabi.o" "$work/raw-operands-support.o" -o "$work/raw-operands-combined.o"
  if [ "$mode" = full ]; then run execute "$work/raw-operands-combined.o" "$work/raw-operands-reference.c"; printf 'PASS raw operand migration: LLVM O%s\n' "$level";
  else
   result=0; execute "$work/raw-operands-combined.o" "$work/raw-operands-reference.c" > "$work/raw-operands-negative.log" 2>&1 || result=$?
   failures=$(grep -c 'raw operand .*wrong result after moves=' "$work/raw-operands-negative.log" || true)
   scalars=$(grep -c 'raw operand [0-4]: wrong result after moves=1' "$work/raw-operands-negative.log" || true)
   if [ "$result" != 1 ] || [ "$failures" != 7 ] || [ "$scalars" != 5 ]; then cat "$work/raw-operands-negative.log" >&2; printf 'Missing LLVM raw operand roots were not detected\n' >&2; exit 1; fi
  fi
 done
done

# Recursive raw-word callees must register their incoming roles before an
# entry check can migrate. Reuse the real root provider, copying policy and
# poison controls; LLVM's independent C controls use a stationary host stack.
mkdir "$work/raw-recursive"

run ruby -e 'source=File.read(ARGV[0]); marker="static int64_t expected("; abort "missing policy boundary" unless source.include?(marker); policy=source.split(marker,2)[0]; abort "missing poison byte" unless policy.sub!("0xA5","0x5A"); abort "missing retired-stack cleanup" unless policy.sub!("free(active);","retired_stacks[migrations]=active;"); abort "missing headroom" unless policy.sub!("limit = moved - 2048;","limit = moved - reserve - 2048;"); File.write(ARGV[3],"#define RAW_NUMERIC_TUPLE_CONTROL 1\n"+File.read(ARGV[1])+"static void *retired_stacks[128];\n"+policy+File.read(ARGV[2]))' "$fixture/recursive_policy.c" "$work/root_layout.h" "$fixture/raw_recursive_policy.inc" "$work/raw-recursive.c"
run ruby -e 'source=File.read(ARGV[0]); marker=".text\n.globl migrateRaw"; abort "missing raw support boundary" unless source.include?(marker); File.write(ARGV[1],source.split(marker,2)[0])' "$work/raw-operands.s" "$work/raw-recursive.s"
for symbol in meh_morestack meh_relocate_address meh_current_fp meh_coro_context_sp meh_uc_sp meh_uc_fp; do
 awk -v symbol="$symbol" '$0==symbol ":" { found=1; print ".text\n.globl " symbol } found && /^.globl / { exit } found { print } END { if(!found) exit 1 }' "$stdlib/runtime/asm/context_linux_x86_64.s" >> "$work/raw-recursive.s"
done
printf '\n.section .note.GNU-stack,"",@progbits\n' >> "$work/raw-recursive.s"
run "${AMD64_RAW_CLANG:-clang}" --target=x86_64-unknown-linux-gnu -c "$work/raw-recursive.s" -o "$work/raw-recursive-support.o"
sed -e 's/jmp rootabi.RootPush/ret/' -e 's/jmp rootabi.RootPop/ret/' "$work/raw-recursive.s" > "$work/raw-recursive-no-roots.s"
run "${AMD64_RAW_CLANG:-clang}" --target=x86_64-unknown-linux-gnu -c "$work/raw-recursive-no-roots.s" -o "$work/raw-recursive-no-roots.o"
printf '#define LLVM_CONTROL 1\n#define RAW_RECURSIVE_HOST_CONTROL 1\n' > "$work/raw-recursive-host.c"
cat "$work/raw-recursive.c" >> "$work/raw-recursive-host.c"
# Share the public controls across bounded, large and captured-address frames.
# Large frames also carry all FP register lanes and a stack-passed FP argument.
recursive_callable_abi=${MEH_AMD64_CALLABLE_ABI:-closed}
for frame in bounded large frame-addresses callbacks; do
 recursive_stdlib="$stdlib"; recursive_driver="$work/raw-recursive.c"; recursive_host="$work/raw-recursive-host.c"
 recursive_source="$work/raw-recursive/main.meh"; missing_pointers=7
 recursive_exports=mehfn.RawDirect,mehfn.RawResult,mehfn.RawNumeric,mehfn.RawMutual,mehfn.RawStack,mehfn.RawFloat,mehfn.RawAlias,mehfn.RawNumericTuple
 cat "$fixture/raw_recursive.meh" "$fixture/raw_numeric_tuple.meh" > "$work/raw-recursive/main.meh"
 if [ "$frame" = callbacks ]; then
  export MEH_AMD64_CALLABLE_ABI=checked
  cat "$fixture/raw_callbacks.meh" >> "$work/raw-recursive/main.meh"
  printf '#define RAW_CALLBACK_CONTROL 1\n' > "$work/callback-driver.c"
  cat "$work/raw-recursive.c" >> "$work/callback-driver.c"; recursive_driver="$work/callback-driver.c"
  printf '#define RAW_CALLBACK_CONTROL 1\n' > "$work/callback-host.c"
  cat "$work/raw-recursive-host.c" >> "$work/callback-host.c"; recursive_host="$work/callback-host.c"
  recursive_exports="$recursive_exports,mehfn.RawCallbacks,mehfn.CallbackRead,mehfn.CallbackAddress,mehfn.CallbackResult,mehfn.RawInvoke"; missing_pointers=8
 fi
 if [ "$frame" = large ]; then
  run ruby "$fixture/large_raw_source.rb" "$work/raw-recursive/main.meh" "$work/raw-recursive/large.meh"
  mv "$work/raw-recursive/large.meh" "$work/raw-recursive/main.meh"
 fi
 if [ "$frame" = frame-addresses ]; then
  cp -R "$stdlib" "$work/frame-stdlib"
  rm -rf "$work/frame-stdlib/runtime"; mkdir "$work/frame-stdlib/runtime"
  printf '@mod runtime\n' > "$work/frame-stdlib/runtime/runtime.meh"
  cat "$fixture/frame_address_runtime.meh" >> "$work/frame-stdlib/runtime/runtime.meh"
  cp "$fixture/context_sp_abi.meh" "$work/frame-stdlib/runtime/context_sp_abi.meh"
  cp "$fixture/signal_context_abi.meh" "$work/frame-stdlib/runtime/signal_context_abi.meh"
  sed '/^@mod runtime$/d' "$fixture/context_sp_abi.meh" "$fixture/signal_context_abi.meh" > "$work/frame-runtime.meh"
  cat "$fixture/frame_address_runtime.meh" >> "$work/frame-runtime.meh"
  printf '@inc runtime\n' >> "$work/raw-recursive/main.meh"
  cat "$fixture/frame_address_calls.meh" >> "$work/raw-recursive/main.meh"
  recursive_stdlib="$work/frame-stdlib"; missing_pointers=11
  printf '#define RAW_FRAME_ADDRESS_CONTROL 1\n' > "$work/frame-driver.c"
  cat "$work/raw-recursive.c" >> "$work/frame-driver.c"; recursive_driver="$work/frame-driver.c"
  printf '#define RAW_FRAME_ADDRESS_CONTROL 1\n' > "$work/frame-host.c"
  cat "$work/raw-recursive-host.c" >> "$work/frame-host.c"; recursive_host="$work/frame-host.c"
  run ruby -e 'runtime=File.read(ARGV[0]); source=File.read(ARGV[1]).sub("@inc runtime\n","").gsub("runtime.Read","Read"); File.write(ARGV[2],runtime+source)' "$work/frame-runtime.meh" "$work/raw-recursive/main.meh" "$work/frame-reference.meh"
  recursive_source="$work/frame-reference.meh"; recursive_exports="$recursive_exports,mehfn.RawFrame,mehfn.RawContextFrame,mehfn.RawSignalSP,mehfn.RawSignalFP"
  : > "$work/frame-leaves.s"
  for symbol in meh_current_fp meh_relocate_address meh_coro_context_sp meh_uc_sp meh_uc_fp; do
   awk -v symbol="$symbol" '$0==symbol ":" { found=1; print ".text\n.globl " symbol } found && /^.globl / { exit } found { print } END { if(!found) exit 1 }' "$stdlib/runtime/asm/context_linux_x86_64.s" >> "$work/frame-leaves.s"
  done
  printf '\n.section .note.GNU-stack,"",@progbits\n' >> "$work/frame-leaves.s"
  run "${AMD64_RAW_CLANG:-clang}" --target=x86_64-unknown-linux-gnu -c "$work/frame-leaves.s" -o "$work/frame-leaves.o"
 fi
for pipeline in legacy local registers; do
 native build "$work/raw-recursive/main.meh" --stdlib "$recursive_stdlib" --target linux/amd64 --runtime full --force -o "$work/rawRecursive.o"
 for mode in full no-roots; do
  support="$work/raw-recursive-support.o"; if [ "$mode" = no-roots ]; then support="$work/raw-recursive-no-roots.o"; fi
  run "${AMD64_FREESTANDING_LD:-ld.lld}" -r "$work/rawRecursive.o" "$work/rootabi.o" "$support" -o "$work/raw-recursive-combined.o"
  if [ "$mode" = full ]; then
   run execute "$work/raw-recursive-combined.o" "$recursive_driver"
   run execute "$work/raw-recursive-combined.o" "$recursive_host"
  else
   result=0; execute "$work/raw-recursive-combined.o" "$recursive_driver" > "$work/raw-recursive-negative.log" 2>&1 || result=$?
   pointers=$(grep -c 'raw recursion .* depth=160: wrong result after moves=' "$work/raw-recursive-negative.log" || true)
   numeric=$(grep -c 'raw recursion 2 ' "$work/raw-recursive-negative.log" || true)
   if [ "$result" != 1 ] || [ "$pointers" != "$missing_pointers" ] || [ "$numeric" != 0 ]; then cat "$work/raw-recursive-negative.log" >&2; printf 'Missing recursive raw roots were not detected\n' >&2; exit 1; fi
  fi
 done
 printf 'PASS raw recursive migration and C ABI (%s): native %s\n' "$frame" "$pipeline"
done
run env MEH_BACKEND=llvm "$compiler" emit-ir "$recursive_source" --stdlib "$stdlib" --freestanding --runtime none --target linux/amd64 --force -o "$work/raw-recursive.ll"
run "${LLVM_OPT:-opt}" --passes=internalize,globaldce,verify "--internalize-public-api-list=$recursive_exports" "$work/raw-recursive.ll" -o "$work/raw-recursive.bc"
printf '#define RAW_RECURSIVE_PREFIX "mehfn."\n' > "$work/raw-recursive-reference.c"
cat "$recursive_host" >> "$work/raw-recursive-reference.c"
for level in 0 2; do
 passes=verify; if [ "$level" = 2 ]; then passes='default<O2>,verify'; fi
 run "${LLVM_OPT:-opt}" "--passes=$passes" "$work/raw-recursive.bc" -o "$work/raw-recursive-optimised.bc"
 run "${LLVM_LLC:-llc}" -O"$level" -filetype=obj -relocation-model=pic "$work/raw-recursive-optimised.bc" -o "$work/raw-recursive-reference.o"
 if [ "$frame" = frame-addresses ]; then
  run "${AMD64_FREESTANDING_LD:-ld.lld}" -r "$work/raw-recursive-reference.o" "$work/frame-leaves.o" -o "$work/frame-reference.o"
  cp "$work/frame-reference.o" "$work/raw-recursive-reference.o"
 fi
 run execute "$work/raw-recursive-reference.o" "$work/raw-recursive-reference.c"
 printf 'PASS raw recursive C ABI (%s): LLVM O%s\n' "$frame" "$level"
done
done
export MEH_AMD64_CALLABLE_ABI=$recursive_callable_abi

run ruby "$fixture/map_runtime_source.rb" "$stdlib" "$work" "$version" collections
for pipeline in legacy local registers; do
 native build "$work/collections-provider/main.meh" --stdlib "$work/collections-stdlib" --target linux/amd64 --runtime full --force -o "$work/collection.o"
 for mode in full no-roots; do
  support="$work/support.o"; if [ "$mode" = no-roots ]; then support="$work/no-roots.o"; fi
  run "${AMD64_FREESTANDING_LD:-ld.lld}" -r "$work/collection.o" "$work/rootabi.o" "$support" -o "$work/combined.o"
  if [ "$mode" = full ]; then run execute "$work/combined.o" "$work/driver.c"; printf 'PASS collection entry migration: native %s\n' "$pipeline";
  else expect_missing "$work/combined.o" "$work/driver.c"; fi
 done
done
# Exercise production byte helpers (including the relative portable import)
# and owned string constructors with caller-frame input and output buffers.
run ruby -e 'source=File.read(ARGV[0]); marker="static int64_t expected("; abort "missing policy boundary" unless source.include?(marker); policy=source.split(marker,2)[0]; abort "missing poison byte" unless policy.sub!("0xA5","0x5A"); abort "missing retired-stack cleanup" unless policy.sub!("free(active);","retired_stacks[migrations]=active;"); abort "missing poison loop" unless policy.sub!("retired[i]=0x5A;","retired[i]=0x5A;\n\tretired[capacity-1]=0;"); abort "missing stack limit update" unless policy.sub!("limit = moved - 2048;","limit = (uintptr_t)active;"); File.write(ARGV[3],File.read(ARGV[1])+"static void *retired_stacks[128];\n"+policy+File.read(ARGV[2]))' "$fixture/recursive_policy.c" "$work/root_layout.h" "$fixture/buffer_policy.inc" "$work/buffer-driver.c"
printf '#define BUFFER_LLVM 1\n' > "$work/buffer-reference.c"
cat "$work/buffer-driver.c" >> "$work/buffer-reference.c"
run ruby -e 'source=File.read(ARGV[0]); marker=".text\n.globl mapGrow"; abort "missing support boundary" unless source.include?(marker); source=source.split(marker,2)[0]; abort "missing word address selectors" unless source.scan("lea (%rsp,%rax,8)").length==4; File.write(ARGV[1],source.gsub("lea (%rsp,%rax,8)","lea (%rsp,%rax,1)"))' "$fixture/collection_probe.s" "$work/buffer-support.s"
cat >> "$work/buffer-support.s" <<'ASM'
.text
.globl mehfn.runtimeRawAlloc
mehfn.runtimeRawAlloc:
 push %rbp
 mov %rsp,%rbp
 call buffer_alloc
 push %rax
 sub $8,%rsp
 mov $1024,%edi
 call meh_morestack
 mov -8(%rbp),%rax
 mov %rbp,%rsp
 pop %rbp
 ret
ASM
for symbol in meh_morestack meh_relocate_address meh_current_fp; do
 awk -v symbol="$symbol" '$0==symbol ":" { found=1; print ".text\n.globl " symbol } found && /^.globl / { exit } found { print } END { if(!found) exit 1 }' "$stdlib/runtime/asm/context_linux_x86_64.s" >> "$work/buffer-support.s"
done
printf '\n.section .note.GNU-stack,"",@progbits\n' >> "$work/buffer-support.s"
run "${AMD64_RAW_CLANG:-clang}" --target=x86_64-unknown-linux-gnu -c "$work/buffer-support.s" -o "$work/buffer-support.o"
sed 's/jmp rootabi.RootPush/ret/' "$work/buffer-support.s" > "$work/buffer-no-roots.s"
run "${AMD64_RAW_CLANG:-clang}" --target=x86_64-unknown-linux-gnu -c "$work/buffer-no-roots.s" -o "$work/buffer-no-roots.o"
expect_buffer_missing() {
 result=0; execute "$1" "$2" > "$work/buffer-negative.log" 2>&1 || result=$?
 # Fourteen cases require relocated addresses. Alias, non-positive lengths
 # and null/empty string controls still have their declared semantics.
 failures=$(grep -c 'buffer entry .*wrong result after moves=' "$work/buffer-negative.log" || true)
 if [ "$result" != 1 ] || [ "$failures" != 14 ]; then cat "$work/buffer-negative.log" >&2; printf 'Missing buffer entry roots were not detected\n' >&2; exit 1; fi
}
run ruby "$fixture/buffer_runtime_source.rb" "$stdlib" "$work" "$version"
for pipeline in legacy local registers; do
 native build "$work/buffer-provider/main.meh" --stdlib "$work/buffer-stdlib" --target linux/amd64 --runtime full --force -o "$work/buffer.o"
 for mode in full no-roots; do
  support="$work/buffer-support.o"; if [ "$mode" = no-roots ]; then support="$work/buffer-no-roots.o"; fi
  run "${AMD64_FREESTANDING_LD:-ld.lld}" -r "$work/buffer.o" "$work/rootabi.o" "$support" -o "$work/buffer-combined.o"
  if [ "$mode" = full ]; then run execute "$work/buffer-combined.o" "$work/buffer-driver.c"; printf 'PASS buffer entry migration: native %s\n' "$pipeline";
  else expect_buffer_missing "$work/buffer-combined.o" "$work/buffer-driver.c"; fi
 done
done
entries=mehfn.bytesMoveRaw,mehfn.bytesMovePortableRaw,mehfn.bytesCopyUnalignedRaw,mehfn.bytesZeroRaw,mehfn.strNew,mehfn.strFromCstring
for mode in full omit-buffer-entry-registration; do
 run ruby "$fixture/map_runtime_ir.rb" "$work/full.ll" "$work/buffer-$mode.ll" "$mode" buffers
 run "${LLVM_OPT:-opt}" --passes=internalize,globaldce,verify "--internalize-public-api-list=$entries" "$work/buffer-$mode.ll" -o "$work/buffer.bc"
 for level in 0 2; do
  passes=verify; if [ "$level" = 2 ]; then passes='default<O2>,verify'; fi
  run "${LLVM_OPT:-opt}" "--passes=$passes" "$work/buffer.bc" -o "$work/buffer-optimised.bc"
  run "${LLVM_LLC:-llc}" -O"$level" -filetype=obj -relocation-model=pic "$work/buffer-optimised.bc" -o "$work/buffer-reference.o"
  run "${AMD64_FREESTANDING_LD:-ld.lld}" -r "$work/buffer-reference.o" "$work/rootabi.o" "$work/buffer-support.o" -o "$work/buffer-combined.o"
  if [ "$mode" = full ]; then run execute "$work/buffer-combined.o" "$work/buffer-reference.c"; printf 'PASS buffer entry migration: LLVM O%s\n' "$level";
  else expect_buffer_missing "$work/buffer-combined.o" "$work/buffer-reference.c"; fi
 done
done

mkdir -p "$work/schema-stdlib/runtime" "$work/schema-source"
cp "$work/collections-stdlib/runtime/manifest.json" "$work/schema-stdlib/runtime/manifest.json"
ln -s "$stdlib/os" "$work/schema-stdlib/os"
while IFS='|' read -r entry declaration caller; do
 printf '@mod runtime\n%s\n' "$declaration" > "$work/schema-stdlib/runtime/runtime.meh"
 printf '@inc runtime\n@mod runtime\n%s\n' "$caller" > "$work/schema-source/main.meh"
 if native_command build "$work/schema-source/main.meh" --stdlib "$work/schema-stdlib" --target linux/amd64 --runtime full --force -o "$work/rejected.o" > "$work/rejected.log" 2>&1; then
  printf 'Incompatible raw frame ABI was accepted\n' >&2; exit 1
 fi
 if ! grep -F "incompatible runtime $entry frame signature" "$work/rejected.log" > /dev/null || [ -e "$work/rejected.o" ]; then cat "$work/rejected.log" >&2; exit 1; fi
done <<'CASES'
hashBytes|fn hashBytes(data:uint64,count:float64) uint64 { ret uint64(0) }|fn Schema(data:uint64) uint64 { ret hashBytes(data,8.0) }
hashBytes|fn hashBytes(data:int64,count:int64) uint64 { ret uint64(0) }|fn Schema(data:int64) uint64 { ret hashBytes(data,8) }
hashBytes|fn hashBytes(data:uint64,count:int64) bool { ret false }|fn Schema(data:uint64) bool { ret hashBytes(data,8) }
hashBytes|fn hashBytes(data:uint64,count:int64,extra:uint64) uint64 { ret extra }|fn Schema(data:uint64) uint64 { ret hashBytes(data,8,uint64(0)) }
hashBytes|fn hashBytes(data:uint32,count:int64) uint64 { ret uint64(data) }|fn Schema(data:uint32) uint64 { ret hashBytes(data,8) }
hashBytes|fn hashBytes(data:uint64,count:int64) uint32 { ret uint32(0) }|fn Schema(data:uint64) uint32 { ret hashBytes(data,8) }
bytesMoveRaw|fn bytesMoveRaw(destination:uint64,source:uint64,count:uint64) {}|fn Schema(destination:uint64,source:uint64) { bytesMoveRaw(destination,source,uint64(8)) }
bytesZeroRaw|fn bytesZeroRaw(destination:uint32,count:int64) {}|fn Schema(destination:uint32) { bytesZeroRaw(destination,8) }
strNew|fn strNew(data:uint64,length:int64) uint64 { ret uint64(0) }|fn Schema(data:uint64) uint64 { ret strNew(data,8) }
strNew|fn strNew(data:uint64,length:uint32) string { ret "" }|fn Schema(data:uint64) string { ret strNew(data,uint32(8)) }
strFromCstring|fn strFromCstring(data:int64) string { ret "" }|fn Schema(data:int64) string { ret strFromCstring(data) }
CASES
# A matching name outside the selected SDK grants no raw-frame authority.
printf '@mod runtime\nfn Anchor() {}\n' > "$work/schema-stdlib/runtime/runtime.meh"
cat > "$work/schema-source/main.meh" <<'MEH'
@inc runtime
@mod runtime
fn hashBytes(data:float64,count:int64) float64 { ret data }
fn Schema(data:float64) float64 { ret hashBytes(data,8) }
MEH
native build "$work/schema-source/main.meh" --stdlib "$work/schema-stdlib" --target linux/amd64 --runtime full --force -o "$work/ordinary.o"
[ ! -s "$work/denied.log" ] || { cat "$work/denied.log" >&2; exit 1; }

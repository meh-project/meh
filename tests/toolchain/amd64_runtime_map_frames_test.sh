#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: amd64_runtime_map_frames_test.sh COMPILER [STDLIB]}
stdlib=${2:-$root/stdlib}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler";; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib";; esac
work=$(mktemp -d "${TMPDIR:-/tmp}/meh-map-frames.XXXXXX")
cleanup() {
 result=$?
 if [ "$result" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$work";
 else printf 'Map frame artefacts: %s\n' "$work" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
run() { if ! "$@" > "$work/command.log" 2>&1; then cat "$work/command.log" >&2; exit 1; fi; }
fixture="$root/tests/toolchain/fixtures/morestack_migration"
mkdir "$work/source" "$work/deny"
: > "$work/mehkfile"
printf 'fn main() { values=map[int64]int64{7:11}; values[7]=22 }\n' > "$work/source/main.meh"
export MEH_CACHE_DIR="$work/cache" MEH_DENIED_TOOL_LOG="$work/denied.log"
native() { run env PATH="$work/deny:$PATH" LLVM_OPT="$work/deny/opt" LLVM_LLC="$work/deny/llc" LLVM_AS="$work/deny/llvm-as" LLVM_LINK="$work/deny/llvm-link" "$@"; }
# Keep the actual runtime bodies and signatures; externalise unrelated helpers
# so a controlled callback can migrate and poison its caller's stack image.
run env MEH_BACKEND=llvm "$compiler" emit-ir "$work/source/main.meh" --stdlib "$stdlib" --target linux/amd64 --runtime full --shared-runtime embedded --static-runtime --static-stdlib -O debug --force -o "$work/full.ll"
run ruby "$fixture/map_runtime_ir.rb" "$work/full.ll" "$work/map.ll"
run "${LLVM_OPT:-opt}" --passes=internalize,globaldce,verify --internalize-public-api-list=mehfn.mapSet "$work/map.ll" -o "$work/map.bc"
run ruby "$fixture/native_roots.rb" "$stdlib" "$work"
run ruby -e 'source=File.read(ARGV[0]); marker="static int64_t expected("; abort "missing migration policy boundary" unless source.include?(marker); File.write(ARGV[3],File.read(ARGV[1])+source.split(marker,2)[0]+File.read(ARGV[2]))' "$fixture/recursive_policy.c" "$work/root_layout.h" "$fixture/map_policy.inc" "$work/driver.c"
cp "$fixture/map_probe.s" "$work/support.s"
for symbol in meh_morestack meh_relocate_address meh_current_fp; do
 awk -v symbol="$symbol" '$0==symbol ":" { found=1; print ".text\n.globl " symbol } found && /^.globl / { exit } found { print } END { if(!found) exit 1 }' "$stdlib/runtime/asm/context_linux_x86_64.s" >> "$work/support.s"
done
printf '\n.section .note.GNU-stack,"",@progbits\n' >> "$work/support.s"
run "${AMD64_RAW_CLANG:-clang}" --target=x86_64-unknown-linux-gnu -c "$work/support.s" -o "$work/support.o"
cat > "$work/deny/blocked" <<'BLOCK'
#!/bin/sh
printf '%s\n' "$0" >> "$MEH_DENIED_TOOL_LOG"
exit 97
BLOCK
chmod +x "$work/deny/blocked"
for tool in opt llc llvm-as llvm-link clang clang++ ld ld.lld; do ln -s blocked "$work/deny/$tool"; done
native MEH_BACKEND=amd64-native MEH_BACKEND_OBJECT_ONLY=1 "$compiler" build "$work/rootabi/main.meh" --stdlib "$stdlib" --target linux/amd64 --runtime full --force -o "$work/rootabi.o"
execute() {
 if [ -n "${AMD64_RAW_RUNNER:-}" ]; then "$AMD64_RAW_RUNNER" "$1" "$work/driver.c";
 else "${CC:-cc}" -std=c11 -O2 -Wall -Wextra -Werror "$work/driver.c" "$1" -o "$work/check" && "$work/check"; fi
}
for level in 0 2; do
 passes=verify; if [ "$level" = 2 ]; then passes='default<O2>,verify'; fi
 run "${LLVM_OPT:-opt}" "--passes=$passes" "$work/map.bc" -o "$work/optimised.bc"
 run "${LLVM_LLC:-llc}" -O"$level" -filetype=obj -relocation-model=pic "$work/optimised.bc" -o "$work/map.o"
 run "${AMD64_FREESTANDING_LD:-ld.lld}" -r "$work/map.o" "$work/rootabi.o" "$work/support.o" -o "$work/combined.o"
 run execute "$work/combined.o"
 printf 'PASS runtime map replacement callback migration: LLVM O%s\n' "$level"
 if [ "$level" = 0 ]; then
 run ruby "$fixture/map_runtime_ir.rb" "$work/full.ll" "$work/no-roots.ll" omit-incoming-roots
 run "${LLVM_OPT:-opt}" --passes=internalize,globaldce,verify --internalize-public-api-list=mehfn.mapSet "$work/no-roots.ll" -o "$work/no-roots.bc"
 fi
 # Keep address-home roots but omit the two incoming slot roots. Only a
 # semantic failure after one move satisfies this negative control.
 run "${LLVM_OPT:-opt}" "--passes=$passes" "$work/no-roots.bc" -o "$work/no-roots-optimised.bc"
 run "${LLVM_LLC:-llc}" -O"$level" -filetype=obj -relocation-model=pic "$work/no-roots-optimised.bc" -o "$work/no-roots-map.o"
 run "${AMD64_FREESTANDING_LD:-ld.lld}" -r "$work/no-roots-map.o" "$work/rootabi.o" "$work/support.o" -o "$work/no-roots.o"
 status=0
 execute "$work/no-roots.o" > "$work/no-roots.log" 2>&1 || status=$?
 if [ "$status" != 1 ] || ! grep -F 'runtime map frames: replacement pointers or numeric payload changed (moves=1 ' "$work/no-roots.log" > /dev/null; then
  cat "$work/no-roots.log" >&2; printf 'Missing map frame registration was not detected\n' >&2; exit 1
 fi
done
# Compile the same production map body natively using only its declared
# dependencies. Keep SDK discovery/version checks and the public map layout.
version=$("$compiler" --version)
run ruby "$fixture/map_runtime_source.rb" "$stdlib" "$work" "$version"
cp "$work/support.s" "$work/native-support.s"
cat >> "$work/native-support.s" <<'ASM'
.text
.globl mehfn.mapSet
mehfn.mapSet:
 jmp nativeMap.Run
.globl mapGrow
mapGrow:
 jmp mehfn.mapGrow
.globl mapNilDeref
mapNilDeref:
 jmp mehfn.mapNilDeref
ASM
run "${AMD64_RAW_CLANG:-clang}" --target=x86_64-unknown-linux-gnu -c "$work/native-support.s" -o "$work/native-support.o"
sed -e 's/jmp rootabi.RootPush/ret/' -e 's/jmp rootabi.RootPop/ret/' "$work/native-support.s" > "$work/native-no-roots.s"
run "${AMD64_RAW_CLANG:-clang}" --target=x86_64-unknown-linux-gnu -c "$work/native-no-roots.s" -o "$work/native-no-roots-support.o"
for pipeline in legacy local registers; do
 native MEH_BACKEND=amd64-native MEH_BACKEND_OBJECT_ONLY=1 MEH_AMD64_PIPELINE="$pipeline" "$compiler" build "$work/native-provider/main.meh" --stdlib "$work/native-stdlib" --target linux/amd64 --runtime full --force -o "$work/nativeMap.o"
 run "${AMD64_FREESTANDING_LD:-ld.lld}" -r "$work/nativeMap.o" "$work/rootabi.o" "$work/native-support.o" -o "$work/native-combined.o"
 run execute "$work/native-combined.o"
 printf 'PASS runtime map replacement callback migration: native %s\n' "$pipeline"
 run "${AMD64_FREESTANDING_LD:-ld.lld}" -r "$work/nativeMap.o" "$work/rootabi.o" "$work/native-no-roots-support.o" -o "$work/native-no-roots.o"
 status=0
 execute "$work/native-no-roots.o" > "$work/native-no-roots.log" 2>&1 || status=$?
 if [ "$status" != 1 ] || ! grep -F 'runtime map frames: replacement pointers or numeric payload changed (moves=1 ' "$work/native-no-roots.log" > /dev/null; then
  cat "$work/native-no-roots.log" >&2; printf 'Missing native map frame registration was not detected\n' >&2; exit 1
 fi
done
[ ! -s "$work/denied.log" ] || { cat "$work/denied.log" >&2; exit 1; }
# Set growth also holds a caller's key slot across allocation. Reuse the
# migration policy; the address-looking key must remain an ordinary integer.
run ruby -e 's=File.read(ARGV[0]); marker="static int64_t expected("; abort "missing migration policy boundary" unless s.include?(marker); File.write(ARGV[3],File.read(ARGV[1])+s.split(marker,2)[0]+File.read(ARGV[2]))' "$fixture/recursive_policy.c" "$work/root_layout.h" "$fixture/set_policy.inc" "$work/set-driver.c"
run ruby -e 's=File.read(ARGV[0]).gsub("run_map","run_set").gsub("map_argument","set_argument").gsub("mehfn.mapSet","mehfn.setAdd"); abort "missing key slot setup" unless s.sub!(" movq $7,(%rsp)\n mov moving_bait(%rip),%rax\n mov %rax,8(%rsp)"," mov moving_bait(%rip),%rax\n mov %rax,(%rsp)"); File.write(ARGV[1],s)' "$work/support.s" "$work/set-support.s"
cat >> "$work/set-support.s" <<'ASM'
.text
.globl mehfn.setGrow
.globl setGrow
mehfn.setGrow:
setGrow:
 jmp map_callback
.globl mehfn.trapWrite
mehfn.trapWrite:
 jmp trapWrite
.globl mehfn.runtimeAbort
mehfn.runtimeAbort:
 jmp runtimeAbort
ASM
run "${AMD64_RAW_CLANG:-clang}" --target=x86_64-unknown-linux-gnu -c "$work/set-support.s" -o "$work/set-support.o"
set_execute() {
 if [ -n "${AMD64_RAW_RUNNER:-}" ]; then "$AMD64_RAW_RUNNER" "$1" "$work/set-driver.c";
 else "${CC:-cc}" -std=c11 -O2 -Wall -Wextra -Werror "$work/set-driver.c" "$1" -o "$work/set-check" && "$work/set-check"; fi
}
for mode in full omit-incoming-roots; do
 run ruby "$fixture/map_runtime_ir.rb" "$work/full.ll" "$work/set-$mode.ll" "$mode" set
 run "${LLVM_OPT:-opt}" --passes=internalize,globaldce,verify --internalize-public-api-list=mehfn.setAdd "$work/set-$mode.ll" -o "$work/set-base.bc"
 for level in 0 2; do
  passes=verify; if [ "$level" = 2 ]; then passes='default<O2>,verify'; fi
  run "${LLVM_OPT:-opt}" "--passes=$passes" "$work/set-base.bc" -o "$work/set.bc"
  run "${LLVM_LLC:-llc}" -O"$level" -filetype=obj -relocation-model=pic "$work/set.bc" -o "$work/set.o"
  run "${AMD64_FREESTANDING_LD:-ld.lld}" -r "$work/set.o" "$work/rootabi.o" "$work/set-support.o" -o "$work/set-combined.o"
  if [ "$mode" = full ]; then
   run set_execute "$work/set-combined.o"
   printf 'PASS runtime set growth migration: LLVM O%s\n' "$level"
  else
   result=0; set_execute "$work/set-combined.o" > "$work/set-negative.log" 2>&1 || result=$?
   if [ "$result" != 1 ] || ! grep -F 'runtime set frames: key slot changed (moves=1 ' "$work/set-negative.log" > /dev/null; then
    cat "$work/set-negative.log" >&2; printf 'Missing LLVM set key root was not detected\n' >&2; exit 1
   fi
  fi
 done
done
run ruby "$fixture/map_runtime_source.rb" "$stdlib" "$work" "$version" set
cp "$work/set-support.s" "$work/set-native-support.s"
cat >> "$work/set-native-support.s" <<'ASM'
.text
.globl mehfn.setAdd
mehfn.setAdd:
 jmp nativeSet.Run
ASM
run "${AMD64_RAW_CLANG:-clang}" --target=x86_64-unknown-linux-gnu -c "$work/set-native-support.s" -o "$work/set-native-support.o"
sed -e 's/jmp rootabi.RootPush/ret/' -e 's/jmp rootabi.RootPop/ret/' "$work/set-native-support.s" > "$work/set-no-roots.s"
run "${AMD64_RAW_CLANG:-clang}" --target=x86_64-unknown-linux-gnu -c "$work/set-no-roots.s" -o "$work/set-no-roots-support.o"
for pipeline in legacy local registers; do
 native MEH_BACKEND=amd64-native MEH_BACKEND_OBJECT_ONLY=1 MEH_AMD64_PIPELINE="$pipeline" "$compiler" build "$work/set-provider/main.meh" --stdlib "$work/set-stdlib" --target linux/amd64 --runtime full --force -o "$work/nativeSet.o"
 for mode in native no-roots; do
  run "${AMD64_FREESTANDING_LD:-ld.lld}" -r "$work/nativeSet.o" "$work/rootabi.o" "$work/set-$mode-support.o" -o "$work/set-native-combined.o"
  if [ "$mode" = native ]; then
   run set_execute "$work/set-native-combined.o"
   printf 'PASS runtime set growth migration: native %s\n' "$pipeline"
  else
   result=0; set_execute "$work/set-native-combined.o" > "$work/set-negative.log" 2>&1 || result=$?
   if [ "$result" != 1 ] || ! grep -F 'runtime set frames: key slot changed (moves=1 ' "$work/set-negative.log" > /dev/null; then
    cat "$work/set-negative.log" >&2; printf 'Missing native set key root was not detected\n' >&2; exit 1
   fi
  fi
 done
done
[ ! -s "$work/denied.log" ] || { cat "$work/denied.log" >&2; exit 1; }
# Reuse the same production roots and migration policy for the environment
# output boundary. Force the generated entry check to migrate before the body
# receives its output address. LLVM also migrates in lookup and publication;
# the native fixture producer is nonmigrating, and publication moves its stack.
run ruby -e 'source=File.read(ARGV[0]); marker="static int64_t expected("; abort "missing migration policy boundary" unless source.include?(marker); policy=source.split(marker,2)[0]; abort "missing retired-stack cleanup" unless policy.scan("free(active);").length==1; policy=policy.sub("free(active);","retired_stacks[migrations] = active;"); File.write(ARGV[3],File.read(ARGV[1])+"static void *retired_stacks[128];\n"+policy+File.read(ARGV[2]))' "$fixture/recursive_policy.c" "$work/root_layout.h" "$fixture/environment_policy.inc" "$work/environment-driver.c"
cp "$fixture/environment_probe.s" "$work/environment-support.s"
for symbol in meh_morestack meh_relocate_address meh_current_fp; do
 awk -v symbol="$symbol" '$0==symbol ":" { found=1; print ".text\n.globl " symbol } found && /^.globl / { exit } found { print } END { if(!found) exit 1 }' "$stdlib/runtime/asm/context_linux_x86_64.s" >> "$work/environment-support.s"
done
printf '\n.section .note.GNU-stack,"",@progbits\n' >> "$work/environment-support.s"
run "${AMD64_RAW_CLANG:-clang}" --target=x86_64-unknown-linux-gnu -c "$work/environment-support.s" -o "$work/environment-support.o"
environment_execute() {
 if [ -n "${AMD64_RAW_RUNNER:-}" ]; then "$AMD64_RAW_RUNNER" "$1" "$work/environment-driver.c";
 else "${CC:-cc}" -std=c11 -O2 -Wall -Wextra -Werror "$work/environment-driver.c" "$1" -o "$work/environment-check" && "$work/environment-check"; fi
}
for mode in full omit-entry-root omit-publisher-root omit-entry-registration; do
 run ruby "$fixture/map_runtime_ir.rb" "$work/full.ll" "$work/environment-$mode.ll" "$mode" environment
 run "${LLVM_OPT:-opt}" --passes=internalize,globaldce,verify --internalize-public-api-list=mehfn.envGetInto,mehfn.runtimeEnvSetInto,mehfn.runtimeEnvUnsetInto "$work/environment-$mode.ll" -o "$work/environment-$mode.bc"
 for level in 0 2; do
  passes=verify; if [ "$level" = 2 ]; then passes='default<O2>,verify'; fi
  run "${LLVM_OPT:-opt}" "--passes=$passes" "$work/environment-$mode.bc" -o "$work/environment.bc"
  run "${LLVM_LLC:-llc}" -O"$level" -filetype=obj -relocation-model=pic "$work/environment.bc" -o "$work/environment.o"
  run "${AMD64_FREESTANDING_LD:-ld.lld}" -r "$work/environment.o" "$work/rootabi.o" "$work/environment-support.o" -o "$work/environment-combined.o"
  if [ "$mode" = full ]; then
   run environment_execute "$work/environment-combined.o"
   printf 'PASS runtime environment output migration: LLVM O%s\n' "$level"
  else
   result=0
   environment_execute "$work/environment-combined.o" > "$work/environment-negative.log" 2>&1 || result=$?
   failures=$(grep -cF 'runtime environment frames: result or marker changed (moves=3 ' "$work/environment-negative.log" || true)
   if [ "$result" != 1 ] || [ "$failures" != 3 ]; then
    cat "$work/environment-negative.log" >&2; printf 'Missing environment output root was not detected\n' >&2; exit 1
   fi
  fi
 done
done
run ruby "$fixture/environment_runtime_source.rb" "$stdlib" "$work" "$version"
cp "$work/environment-support.s" "$work/environment-native-support.s"
cat >> "$work/environment-native-support.s" <<'ASM'
.text
.globl mehfn.envGetInto
mehfn.envGetInto:
 jmp nativeEnvironment.Run
.globl mehfn.runtimeEnvSetInto
mehfn.runtimeEnvSetInto:
 jmp nativeEnvironment.Set
.globl mehfn.runtimeEnvUnsetInto
mehfn.runtimeEnvUnsetInto:
 jmp nativeEnvironment.Unset
.globl strRetain
strRetain:
 jmp mehfn.strRetain
ASM
run "${AMD64_RAW_CLANG:-clang}" --target=x86_64-unknown-linux-gnu -c "$work/environment-native-support.s" -o "$work/environment-native-support.o"
sed -e 's/jmp rootabi.RootPush/ret/' -e 's/jmp rootabi.RootPop/ret/' "$work/environment-native-support.s" > "$work/environment-no-roots.s"
run "${AMD64_RAW_CLANG:-clang}" --target=x86_64-unknown-linux-gnu -c "$work/environment-no-roots.s" -o "$work/environment-no-roots.o"
run ruby -e 'path=ARGV[0]; File.write(path,"#define NATIVE_ENVIRONMENT 1\n"+File.read(path))' "$work/environment-driver.c"
for pipeline in legacy local registers; do
 native MEH_BACKEND=amd64-native MEH_BACKEND_OBJECT_ONLY=1 MEH_AMD64_PIPELINE="$pipeline" "$compiler" build "$work/environment-provider/main.meh" --stdlib "$work/environment-stdlib" --target linux/amd64 --runtime full --force -o "$work/nativeEnvironment.o"
 for mode in full no-roots; do
  support="$work/environment-native-support.o"; if [ "$mode" = no-roots ]; then support="$work/environment-no-roots.o"; fi
  run "${AMD64_FREESTANDING_LD:-ld.lld}" -r "$work/nativeEnvironment.o" "$work/rootabi.o" "$support" -o "$work/environment-native.o"
  if [ "$mode" = full ]; then
   run environment_execute "$work/environment-native.o"
   printf 'PASS runtime environment output migration: native %s\n' "$pipeline"
  else
   result=0
   environment_execute "$work/environment-native.o" > "$work/environment-negative.log" 2>&1 || result=$?
   failures=$(grep -cF 'runtime environment frames: result or marker changed (moves=2 ' "$work/environment-negative.log" || true)
   if [ "$result" != 1 ] || [ "$failures" != 3 ]; then
    cat "$work/environment-negative.log" >&2; printf 'Missing native environment roots were not detected\n' >&2; exit 1
   fi
  fi
 done
done
mkdir "$work/environment-client"
printf 'fn Run() int64 { value,present=envGet("key"); if present { ret len(value) }; ret -1 }\n' > "$work/environment-client/main.meh"
cp "$work/environment-stdlib/runtime/runtime.meh" "$work/environment-original.meh"
for mode in missing wrong-type; do
 run ruby -e 'text=File.read(ARGV[0]); pattern=/@unsafe fn envGetInto\(.*?^}\n/m; abort "missing environment ABI entry" unless text.match?(pattern); replacement=ARGV[2]=="missing" ? "" : "fn envGetInto(result:int64,key:string) {}\n"; File.write(ARGV[1],text.sub(pattern,replacement))' "$work/environment-original.meh" "$work/environment-stdlib/runtime/runtime.meh" "$mode"
 if env PATH="$work/deny:$PATH" MEH_BACKEND=amd64-native MEH_BACKEND_OBJECT_ONLY=1 "$compiler" build "$work/environment-client/main.meh" --stdlib "$work/environment-stdlib" --target linux/amd64 --runtime full --force -o "$work/environment-rejected.o" > "$work/environment-rejected.log" 2>&1; then
  printf 'Incompatible environment output provider was accepted\n' >&2; exit 1
 fi
 diagnostic='native environment calls require a matching output provider'
 if [ "$mode" = wrong-type ]; then diagnostic='native environment output provider has an incompatible signature'; fi
 if ! grep -F "$diagnostic" "$work/environment-rejected.log" > /dev/null || [ -e "$work/environment-rejected.o" ]; then cat "$work/environment-rejected.log" >&2; exit 1; fi
done
[ ! -s "$work/denied.log" ] || { cat "$work/denied.log" >&2; exit 1; }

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
run env PATH="$work/deny:$PATH" MEH_BACKEND=amd64-native MEH_BACKEND_OBJECT_ONLY=1 "$compiler" build "$work/rootabi/main.meh" --stdlib "$stdlib" --target linux/amd64 --runtime full --force -o "$work/rootabi.o"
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
 run env PATH="$work/deny:$PATH" MEH_BACKEND=amd64-native MEH_BACKEND_OBJECT_ONLY=1 MEH_AMD64_PIPELINE="$pipeline" "$compiler" build "$work/native-provider/main.meh" --stdlib "$work/native-stdlib" --target linux/amd64 --runtime full --force -o "$work/nativeMap.o"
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

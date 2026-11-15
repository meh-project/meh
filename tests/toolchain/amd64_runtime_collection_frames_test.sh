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
sed 's/call rootabi.RootPush/nop/' "$work/support.s" > "$work/no-roots.s"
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
run ruby "$fixture/map_runtime_source.rb" "$stdlib" "$work" "$version" collections
for pipeline in legacy local registers; do
 native build "$work/collections-provider/main.meh" --stdlib "$work/collections-stdlib" --target linux/amd64 --runtime full --force -o "$work/collection.o"
 for mode in full no-roots; do
  support="$work/support.o"; if [ "$mode" = no-roots ]; then support="$work/no-roots.o"; fi
  run "${AMD64_FREESTANDING_LD:-ld.lld}" -r "$work/collection.o" "$work/rootabi.o" "$support" -o "$work/combined.o"
  if [ "$mode" = full ]; then run execute "$work/combined.o" "$work/driver.c"; printf 'PASS collection registered-slot migration: native %s\n' "$pipeline";
  else expect_missing "$work/combined.o" "$work/driver.c"; fi
 done
done
mkdir -p "$work/schema-stdlib/runtime" "$work/schema-source"
cp "$work/collections-stdlib/runtime/manifest.json" "$work/schema-stdlib/runtime/manifest.json"
ln -s "$stdlib/os" "$work/schema-stdlib/os"
while IFS='|' read -r declaration caller; do
 printf '@mod runtime\n%s\n' "$declaration" > "$work/schema-stdlib/runtime/runtime.meh"
 printf '@inc runtime\n@mod runtime\n%s\n' "$caller" > "$work/schema-source/main.meh"
 if native_command build "$work/schema-source/main.meh" --stdlib "$work/schema-stdlib" --target linux/amd64 --runtime full --force -o "$work/rejected.o" > "$work/rejected.log" 2>&1; then
  printf 'Incompatible raw frame ABI was accepted\n' >&2; exit 1
 fi
 if ! grep -F 'incompatible runtime hashBytes frame signature' "$work/rejected.log" > /dev/null || [ -e "$work/rejected.o" ]; then cat "$work/rejected.log" >&2; exit 1; fi
done <<'CASES'
fn hashBytes(data:uint64,count:float64) uint64 { ret uint64(0) }|fn Schema(data:uint64) uint64 { ret hashBytes(data,8.0) }
fn hashBytes(data:int64,count:int64) uint64 { ret uint64(0) }|fn Schema(data:int64) uint64 { ret hashBytes(data,8) }
fn hashBytes(data:uint64,count:int64) bool { ret false }|fn Schema(data:uint64) bool { ret hashBytes(data,8) }
fn hashBytes(data:uint64,count:int64,extra:uint64) uint64 { ret extra }|fn Schema(data:uint64) uint64 { ret hashBytes(data,8,uint64(0)) }
fn hashBytes(data:uint32,count:int64) uint64 { ret uint64(data) }|fn Schema(data:uint32) uint64 { ret hashBytes(data,8) }
fn hashBytes(data:uint64,count:int64) uint32 { ret uint32(0) }|fn Schema(data:uint64) uint32 { ret hashBytes(data,8) }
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

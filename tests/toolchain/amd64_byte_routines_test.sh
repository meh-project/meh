#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?fresh compiler required}; stdlib=${2:-$root/stdlib}
linker=${AMD64_FREESTANDING_LD:?explicit ELF linker required}
clang=${AMD64_FREESTANDING_CC:-/usr/bin/clang}
work=$(mktemp -d "${TMPDIR:-/tmp}/meh-amd64-bytes.XXXXXX")
cleanup() { result=$?; if [ "$result" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$work"; else printf 'Byte routine artefacts: %s\n' "$work" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
run() { if ! "$@" > "$work/command.log" 2>&1; then cat "$work/command.log" >&2; exit 1; fi; }
fixture="$root/tests/toolchain/fixtures/amd64_byte_routines"
mkdir -p "$work/project" "$work/deny/bin"
cp "$fixture/main.meh" "$work/project/"
cp "$root/tests/toolchain/fixtures/amd64_freestanding/start.S" "$root/tests/toolchain/fixtures/amd64_freestanding/kernel.ld" "$work/project/"
cat > "$work/linker" <<'LINK'
#!/bin/sh
for argument; do case "$argument" in */mehc-native.o) cp "$argument" "$AMD64_BYTE_OBJECT";; esac; done
exec "$AMD64_BYTE_LINKER" "$@"
LINK
chmod +x "$work/linker"
cat > "$work/deny/bin/blocked" <<'DENY'
#!/bin/sh
printf '%s\n' "$0" >> "$AMD64_BYTE_TOOL_LOG"
exit 97
DENY
chmod +x "$work/deny/bin/blocked"
for tool in opt llc llvm-as llvm-link llvm-readelf llvm-nm; do ln -s blocked "$work/deny/bin/$tool"; done
export AMD64_BYTE_LINKER="$linker" AMD64_BYTE_TOOL_LOG="$work/tools.log" MEH_CACHE_DIR="$work/cache"
build() { env PATH="$work/deny/bin:$PATH" MEH_BACKEND=amd64-native CC="$clang" "$compiler" build "$work/project/main.meh" --stdlib "$stdlib" --target none/amd64 --freestanding --linker "$work/linker" --linker-script "$work/project/kernel.ld" --strip never --force -o "$work/kernel" "$@"; }
execute() { if [ -n "${AMD64_EXECUTABLE_RUNNER:-}" ]; then run "$AMD64_EXECUTABLE_RUNNER" "$work/kernel.elf"; else run "$work/kernel.elf"; fi; }
driver() {
 if [ -n "${AMD64_RAW_RUNNER:-}" ]; then run "$AMD64_RAW_RUNNER" "$1" "$2"
 else run "${CC:-cc}" -std=c11 -O2 -Wall -Wextra -Werror "$2" "$1" -o "$work/driver"; run "$work/driver"
 fi
}
for pipeline in legacy local registers; do
 export MEH_AMD64_PIPELINE="$pipeline"
 for mode in basic minimal; do
  export AMD64_BYTE_OBJECT="$work/$pipeline-$mode.o"
  run build --runtime "$mode"; execute
  cp "$work/kernel.elf" "$work/$pipeline-$mode.elf"
 done
 cmp "$work/$pipeline-basic.o" "$work/$pipeline-minimal.o"
 cmp "$work/$pipeline-basic.elf" "$work/$pipeline-minimal.elf"
 driver "$work/$pipeline-basic.o" "$fixture/driver.c"
 cp "$work/command.log" "$work/$pipeline-driver.log"
done
export AMD64_BYTE_OBJECT="$work/control.o"
# Hosted client objects keep the same libc contracts without a minimal runtime.
mkdir "$work/hosted"
sed '/^@asm/d' "$fixture/main.meh" > "$work/hosted/main.meh"
printf '#define BYTE_PREFIX "bytes."\n' > "$work/hosted-driver.c"
cat "$fixture/driver.c" >> "$work/hosted-driver.c"
for pipeline in legacy local registers; do
 run env PATH="$work/deny/bin:$PATH" MEH_BACKEND=amd64-native MEH_BACKEND_OBJECT_ONLY=1 MEH_AMD64_PIPELINE="$pipeline" "$compiler" build "$work/hosted/main.meh" --stdlib "$stdlib" --target linux/amd64 --runtime full --force -o "$work/bytes.o"
 driver "$work/bytes.o" "$work/hosted-driver.c"
done
# Helper routines need no allocator or heap symbols for zero-length calls.
sed 's/__meh_heap_start = [.]\;//; s/__meh_heap_end = [.]\;//' "$work/project/kernel.ld" > "$work/no-heap.ld"
cp "$work/no-heap.ld" "$work/project/kernel.ld"
printf 'extern fn memset(destination:uint64,value:int32,count:uint64) uint64\n@asm none/amd64 "start.S"\nfn KernelMain() int64 { ret int64(memset(0,-1,0)) }\n' > "$work/project/main.meh"
run build --runtime basic; execute
rejections=0
reject() {
 expected=$1; shift
 cp "$work/kernel.elf" "$work/expected"
 if build "$@" > "$work/reject.log" 2>&1; then cat "$work/reject.log" >&2; exit 1; fi
 grep -Eq "$expected" "$work/reject.log" || { cat "$work/reject.log" >&2; exit 1; }
 cmp "$work/expected" "$work/kernel.elf"
 rejections=$((rejections+1)); cp "$work/reject.log" "$work/reject-$rejections.log"
}
reject 'byte routines require freestanding runtime basic or minimal' --runtime none
printf 'extern fn memcpy(a:uint64,b:uint64,n:uint64) uint64\nfn Copy(a:uint64,b:uint64,n:uint64) uint64 { ret memcpy(a,b,n) }\n' > "$work/hosted/main.meh"
printf 'preserve object\n' > "$work/hosted.o"; cp "$work/hosted.o" "$work/hosted.expected"
if env MEH_BACKEND=amd64-native MEH_BACKEND_OBJECT_ONLY=1 "$compiler" build "$work/hosted/main.meh" --stdlib "$stdlib" --target linux/amd64 --force -o "$work/hosted.o" > "$work/hosted-reject.log" 2>&1; then cat "$work/hosted-reject.log" >&2; exit 1; fi
grep -q 'byte routines require freestanding runtime basic or minimal' "$work/hosted-reject.log"
cmp "$work/hosted.expected" "$work/hosted.o"
for declaration in 'memcpy(a:uint64,b:uint64,n:uint32) uint64' 'memmove(a:uint64,b:uint64,n:uint64) int64' 'memset(a:uint64,b:int32,n:uint64) int64' 'memcmp(a:uint64,b:int32,n:uint64) int32'; do
 printf 'extern fn %s\n@asm none/amd64 "start.S"\nfn KernelMain() int64 { ret int64(%s(0,0,0)) }\n' "$declaration" "${declaration%%(*}" > "$work/project/main.meh"
 reject 'canonical scalar C signature' --runtime basic
done
printf 'extern fn unrelated(a:uint64,b:uint64,n:uint64) uint64\n@asm none/amd64 "start.S"\nfn KernelMain() int64 { ret int64(unrelated(0,0,0)) }\n' > "$work/project/main.meh"
reject 'undefined (symbol|reference).*unrelated' --runtime basic
printf '@asm none/amd64 "start.S"\n@unsafe fn KernelMain() int64 { ret int64(rawAlloc(1)) }\n' > "$work/project/main.meh"
reject 'basic freestanding runtime does not provide heap allocation' --runtime basic
# A local function with a libc spelling retains its analysed source target.
printf '@asm none/amd64 "start.S"\nfn memcmp(a:uint64,b:uint64,n:uint64) int64 { ret int64(a+b+n)+73 }\nfn KernelMain() int64 { ret memcmp(1,2,3)-79 }\n' > "$work/project/main.meh"
run build --runtime none; execute
test ! -s "$work/tools.log" || { cat "$work/tools.log" >&2; exit 1; }
if [ -n "${MEH_TEST_LLVM_COMPILER:-}" ] && [ -n "${AMD64_RAW_OPT:-}" ] && [ -n "${AMD64_RAW_LLC:-}" ]; then
 mkdir "$work/llvm"
 cp "$fixture/main.meh" "$work/project/main.meh"
 run env MEH_BACKEND=llvm "$MEH_TEST_LLVM_COMPILER" emit-ir "$work/project/main.meh" --stdlib "$stdlib" --freestanding --runtime basic --target linux/amd64 --force -o "$work/llvm/control.ll"
 run "$AMD64_RAW_OPT" '--passes=default<O2>' "$work/llvm/control.ll" -o "$work/llvm/control.bc"
 run "$AMD64_RAW_LLC" -filetype=obj "$work/llvm/control.bc" -o "$work/llvm/control.o"
 driver "$work/llvm/control.o" "$fixture/driver.c"
 cp "$work/command.log" "$work/llvm-driver.log"
fi
printf 'Native amd64 byte routines: all pipelines, libc/LLVM controls, guard pages, overlap, ordering and rejection controls pass\n'

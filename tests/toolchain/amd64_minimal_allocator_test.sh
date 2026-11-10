#!/bin/sh
set -eu
ulimit -c 0
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?fresh compiler required}; stdlib=${2:-$root/stdlib}
linker=${AMD64_FREESTANDING_LD:?explicit ELF linker required}
clang=${AMD64_FREESTANDING_CC:-/usr/bin/clang}
work=$(mktemp -d "${TMPDIR:-/tmp}/meh-amd64-allocator.XXXXXX")
cleanup() { result=$?; if [ "$result" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$work"; else printf 'Allocator artefacts: %s\n' "$work" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
run() { if ! "$@" > "$work/command.log" 2>&1; then cat "$work/command.log" >&2; exit 1; fi; }
mkdir -p "$work/project" "$work/deny/bin"
cp "$root/tests/toolchain/fixtures/amd64_minimal_allocator/main.meh" "$work/project/"
cp "$root/tests/toolchain/fixtures/amd64_freestanding/start.S" "$work/project/"
sed 's/ALIGN(8); __meh_heap_start/ALIGN(16); __meh_heap_start/; s/[.] += 32/. += 4096/' "$root/tests/toolchain/fixtures/amd64_freestanding/kernel.ld" > "$work/project/kernel.ld"
# Capture the Meh object for an independent C driver. This linker wrapper does
# no code generation; production still invokes the explicitly selected linker.
cat > "$work/linker" <<'LINK'
#!/bin/sh
for argument; do case "$argument" in */mehc-native.o) cp "$argument" "$AMD64_ALLOC_OBJECT";; esac; done
exec "$AMD64_ALLOC_LINKER" "$@"
LINK
chmod +x "$work/linker"
cat > "$work/deny/bin/blocked" <<'DENY'
#!/bin/sh
printf '%s\n' "$0" >> "$AMD64_ALLOC_TOOL_LOG"
exit 97
DENY
chmod +x "$work/deny/bin/blocked"
for tool in opt llc llvm-as llvm-link llvm-readelf llvm-nm; do ln -s blocked "$work/deny/bin/$tool"; done
export AMD64_ALLOC_LINKER="$linker" AMD64_ALLOC_TOOL_LOG="$work/tools.log" MEH_CACHE_DIR="$work/cache"
build() { env PATH="$work/deny/bin:$PATH" MEH_BACKEND=amd64-native CC="$clang" "$compiler" build "$work/project/main.meh" --stdlib "$stdlib" --target none/amd64 --freestanding --runtime minimal --linker "$work/linker" --linker-script "$work/project/kernel.ld" --strip never --force -o "$work/kernel" "$@"; }
execute() {
 expected=$1; result=0
 if [ -n "${AMD64_EXECUTABLE_RUNNER:-}" ]; then "$AMD64_EXECUTABLE_RUNNER" "$work/kernel.elf" || result=$?; else "$work/kernel.elf" || result=$?; fi
 test "$result" = "$expected" || { printf 'Expected exit %s, got %s\n' "$expected" "$result" >&2; exit 1; }
}
for pipeline in legacy local registers; do
 export MEH_AMD64_PIPELINE="$pipeline" AMD64_ALLOC_OBJECT="$work/$pipeline.o"
 run build; execute 0
 cp "$work/kernel.elf" "$work/$pipeline.elf"
 if [ -n "${AMD64_RAW_RUNNER:-}" ]; then run "$AMD64_RAW_RUNNER" "$work/$pipeline.o" "$root/tests/toolchain/fixtures/amd64_minimal_allocator/driver.c"
 else run "${CC:-cc}" -std=c11 -O2 -Wall -Wextra -Werror -pthread "$root/tests/toolchain/fixtures/amd64_minimal_allocator/driver.c" "$work/$pipeline.o" -o "$work/driver"; run "$work/driver"
 fi
 cp "$work/command.log" "$work/$pipeline-driver.log"
done
export AMD64_ALLOC_OBJECT="$work/control.o"
cp "$work/project/kernel.ld" "$work/aligned.ld"
# Align a deliberately misaligned heap start; the usable extent remains whole.
sed 's/__meh_heap_start = [.]\;/__meh_heap_start = . + 3;/' "$work/aligned.ld" > "$work/project/kernel.ld"
run build; execute 0
cp "$work/aligned.ld" "$work/project/kernel.ld"
# An empty aligned heap admits only zero-size allocations. Inverted bounds
# fail even for zero size, before any cursor is published.
printf '@asm none/amd64 "start.S"\n@unsafe fn KernelMain() int64 { if rawAlloc(0) != rawSymbolAddress("__meh_heap_start") { ret 1 }; ret 0 }\n' > "$work/project/main.meh"
sed 's/[.] += 4096/. += 0/' "$work/aligned.ld" > "$work/project/kernel.ld"
run build; execute 0; execute 0
printf '@asm none/amd64 "start.S"\n@unsafe fn KernelMain() int64 { address = rawAlloc(1); ret int64(address) }\n' > "$work/project/main.meh"
run build; execute 132
printf '@asm none/amd64 "start.S"\n@unsafe fn KernelMain() int64 { address = rawAlloc(0); ret int64(address) }\n' > "$work/project/main.meh"
sed 's/__meh_heap_end = [.]\;/__meh_heap_end = __meh_heap_start - 1;/' "$work/aligned.ld" > "$work/project/kernel.ld"
run build; execute 132
cp "$work/aligned.ld" "$work/project/kernel.ld"
for expression in 'rawAlloc(4097)' 'rawAlloc(uint64(18446744073709551615))' 'rawAlloc(-1)'; do
 printf '@asm none/amd64 "start.S"\n@unsafe fn KernelMain() int64 { address = %s; ret int64(address) }\n' "$expression" > "$work/project/main.meh"
 run build; execute 132
done
# A no-op free needs neither heap bounds nor allocator storage.
printf '@asm none/amd64 "start.S"\n@unsafe fn KernelMain() int64 { rawFree(0); ret 0 }\n' > "$work/project/main.meh"
sed 's/__meh_heap_start = [.]\;//; s/__meh_heap_end = [.]\;//' "$work/aligned.ld" > "$work/project/kernel.ld"
run build; execute 0
rejections=0
reject() {
 expected=$1; shift
 cp "$work/kernel.elf" "$work/expected"
 if build "$@" > "$work/reject.log" 2>&1; then cat "$work/reject.log" >&2; exit 1; fi
 grep -Eq "$expected" "$work/reject.log" || { cat "$work/reject.log" >&2; exit 1; }
 cmp "$work/expected" "$work/kernel.elf"
 rejections=$((rejections+1)); cp "$work/reject.log" "$work/reject-$rejections.log"
}
cp "$root/tests/toolchain/fixtures/amd64_minimal_allocator/main.meh" "$work/project/main.meh"
reject 'requires linker symbols|undefined symbol'
cp "$work/aligned.ld" "$work/project/kernel.ld"
reject 'raw allocation requires freestanding runtime minimal' --runtime none
printf '@asm none/amd64 "start.S"\n@unsafe fn KernelMain() int64 { address = rawAlloc(1.5); ret int64(address) }\n' > "$work/project/main.meh"
reject 'raw allocation requires an analysed integer operand'
printf '@asm none/amd64 "start.S"\n@unsafe fn KernelMain() int64 { ret int64(deep0()) }\n' > "$work/project/main.meh"
index=0
while [ "$index" -lt 18 ]; do
 next=$((index+1))
 printf '@unsafe fn deep%s() uint64 { ret deep%s() }\n' "$index" "$next" >> "$work/project/main.meh"
 index=$next
done
printf '@unsafe fn deep18() uint64 { ret rawAlloc(1) }\n' >> "$work/project/main.meh"
reject 'scalar stack bound'
test ! -s "$work/tools.log" || { cat "$work/tools.log" >&2; exit 1; }
printf 'Native amd64 minimal allocator: all pipelines, concurrent first use, boundaries, overflow and rejection controls pass\n'

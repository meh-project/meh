#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?fresh compiler required}; stdlib=${2:-$root/stdlib}
work=$(mktemp -d "${TMPDIR:-/tmp}/meh-amd64-raw.XXXXXX")
cleanup() { result=$?; if [ "$result" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$work"; else printf 'Raw memory artefacts: %s\n' "$work" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
run() { if ! "$@" > "$work/command.log" 2>&1; then cat "$work/command.log" >&2; exit 1; fi; }
fixture="$root/tests/toolchain/fixtures/amd64_raw_memory"
mkdir -p "$work/object" "$work/image" "$work/plain" "$work/deny/bin"
cp "$fixture/main.meh" "$work/object/main.meh"; cp "$fixture/executable.meh" "$work/image/main.meh"; cp "$fixture/plain.meh" "$work/plain/main.meh"
cat > "$work/deny/bin/blocked" <<'DENY'
#!/bin/sh
printf '%s\n' "$0" >> "$AMD64_RAW_TOOL_LOG"
exit 97
DENY
chmod +x "$work/deny/bin/blocked"
for tool in opt llc llvm-as llvm-link clang clang++ ld ld.lld; do ln -s blocked "$work/deny/bin/$tool"; done
export AMD64_RAW_TOOL_LOG="$work/tools.log" MEH_CACHE_DIR="$work/cache"
native() { run env PATH="$work/deny/bin:$PATH" MEH_LLVM_PREFIX="$work/deny" MEH_BACKEND=amd64-native "$compiler" build "$@" --stdlib "$stdlib" --target linux/amd64 --strip never --force; }
driver() {
 if [ -n "${AMD64_RAW_RUNNER:-}" ]; then run "$AMD64_RAW_RUNNER" "$1" "$2"
 else run "${CC:-cc}" -std=c11 -O2 -Wall -Wextra -Werror -pthread "$2" "$1" -o "$work/driver"; run "$work/driver"
 fi
}
execute() { if [ -n "${AMD64_EXECUTABLE_RUNNER:-}" ]; then run "$AMD64_EXECUTABLE_RUNNER" "$1"; else run "$1"; fi; }
for pipeline in legacy local registers; do
 export MEH_AMD64_PIPELINE="$pipeline"
 mkdir "$work/$pipeline"
 MEH_BACKEND_OBJECT_ONLY=1 native "$work/object/main.meh" -o "$work/$pipeline/rawmem.o"
 driver "$work/$pipeline/rawmem.o" "$fixture/driver.c"
 MEH_BACKEND_OBJECT_ONLY=1 native "$work/plain/main.meh" -o "$work/$pipeline/plain.o"
 driver "$work/$pipeline/plain.o" "$fixture/plain-driver.c"
 MEH_BACKEND_OBJECT_ONLY= native "$work/image/main.meh" -o "$work/$pipeline/image"
 execute "$work/$pipeline/image"
done
for body in 'fn Bad(address:uint64) int64 { ret rawLoad64(address,0) }' '@unsafe fn Bad() uint64 { ret rawSymbolAddress("foreign.symbol") }' '@unsafe fn Bad() uint64 { ret rawAlloc(8) }' '@unsafe fn Bad(address:uint64) { rawStore(address,uint64(0),"owned") }' '@unsafe fn Bad(address:uint64) int64 { ret rawAtomicAdd64(address,1.5) }'; do
 printf '%s\n' "$body" > "$work/object/main.meh"
 printf 'preserve output\n' > "$work/rejected"; cp "$work/rejected" "$work/expected"
 if env MEH_BACKEND=amd64-native MEH_BACKEND_OBJECT_ONLY=1 "$compiler" build "$work/object/main.meh" --stdlib "$stdlib" --target linux/amd64 --force -o "$work/rejected" > "$work/reject.log" 2>&1; then cat "$work/reject.log" >&2; exit 1; fi
 grep -Eq 'unsafe function|amd64-native:' "$work/reject.log" || { cat "$work/reject.log" >&2; exit 1; }
 cmp "$work/expected" "$work/rejected"
done
test ! -s "$work/tools.log" || { cat "$work/tools.log" >&2; exit 1; }
if [ -n "${MEH_TEST_LLVM_COMPILER:-}" ] && [ -n "${AMD64_RAW_OPT:-}" ] && [ -n "${AMD64_RAW_LLC:-}" ]; then
 mkdir "$work/llvm"
 cp "$fixture/main.meh" "$work/object/main.meh"
 run env MEH_BACKEND=llvm "$MEH_TEST_LLVM_COMPILER" emit-ir "$work/object/main.meh" --stdlib "$stdlib" --freestanding --runtime none --target linux/amd64 --force -o "$work/llvm/control.ll"
 run "$AMD64_RAW_OPT" '--passes=default<O2>' "$work/llvm/control.ll" -o "$work/llvm/control.bc"
 run "$AMD64_RAW_LLC" -filetype=obj "$work/llvm/control.bc" -o "$work/llvm/control.o"
 printf '#define RAW_PREFIX "mehfn.rawmem."\n' > "$work/llvm/driver.c"; cat "$fixture/driver.c" >> "$work/llvm/driver.c"
 driver "$work/llvm/control.o" "$work/llvm/driver.c"
fi
printf 'Native amd64 raw memory: all pipelines, guard pages, typed values, ordering, concurrent atomics, LLVM and rejection controls pass\n'

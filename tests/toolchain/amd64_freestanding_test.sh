#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?fresh compiler required}; stdlib=${2:-$root/stdlib}
linker=${AMD64_FREESTANDING_LD:-}
cc=${AMD64_FREESTANDING_CC:-${CC:-cc}}
work=$(mktemp -d "${TMPDIR:-/tmp}/meh-amd64-freestanding.XXXXXX")
cleanup() { result=$?; if [ "$result" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$work"; else printf 'Freestanding artefacts: %s\n' "$work" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
run() { if ! "$@" > "$work/command.log" 2>&1; then cat "$work/command.log" >&2; exit 1; fi; }
mkdir -p "$work/project" "$work/deny/bin"
cp "$root/tests/toolchain/fixtures/amd64_freestanding/"* "$work/project/"
cat > "$work/deny/bin/blocked" <<'DENY'
#!/bin/sh
printf '%s\n' "$0" >> "$AMD64_FREESTANDING_TOOL_LOG"
exit 97
DENY
chmod +x "$work/deny/bin/blocked"
for tool in opt llc llvm-as llvm-link llvm-readelf llvm-nm; do ln -s blocked "$work/deny/bin/$tool"; done
export AMD64_FREESTANDING_TOOL_LOG="$work/tools.log" MEH_CACHE_DIR="$work/cache"
if [ -z "$linker" ] || [ "$linker" = mld ]; then export MEH_EXTERNAL_TOOLS=deny; fi
build() {
 if [ -n "$linker" ]; then set -- --linker "$linker" "$@"; fi
 env -u MEH_BACKEND PATH="$work/deny/bin:$PATH" CC="$cc" "$compiler" build "$work/project/main.meh" --stdlib "$stdlib" --target none/amd64 --freestanding --linker-script "$work/project/kernel.ld" --strip never --force -o "$work/kernel" "$@"
}
execute() {
 result=0
 if [ -n "${AMD64_EXECUTABLE_RUNNER:-}" ]; then "$AMD64_EXECUTABLE_RUNNER" "$work/kernel.elf" || result=$?; else "$work/kernel.elf" || result=$?; fi
 test "$result" = 7 || { printf 'Expected exit 7, got %s\n' "$result" >&2; exit 1; }
}
for pipeline in legacy local registers; do
 export MEH_AMD64_PIPELINE="$pipeline"
 for mode in none minimal; do
  run build --runtime "$mode"
  cp "$work/kernel.elf" "$work/$pipeline-$mode.elf"
  execute
 done
 cmp "$work/$pipeline-none.elf" "$work/$pipeline-minimal.elf"
done
run build
cmp "$work/registers-none.elf" "$work/kernel.elf"
run build --runtime minimal --entry alternate_start
execute
run ruby - "$work/registers-minimal.elf" "$work/kernel.elf" <<'RUBY'
raise "custom entry ignored" if File.binread(ARGV[0])[24,8]==File.binread(ARGV[1])[24,8]
RUBY
reject() {
 expected=$1; shift
 printf 'preserve output\n' > "$work/kernel.elf"; cp "$work/kernel.elf" "$work/expected"
 if build "$@" > "$work/reject.log" 2>&1; then cat "$work/reject.log" >&2; exit 1; fi
 grep -Fq "$expected" "$work/reject.log" || { cat "$work/reject.log" >&2; exit 1; }
 cmp "$work/expected" "$work/kernel.elf"
}
run build --format elf,raw
test -s "$work/kernel.img"
cp "$work/kernel.img" "$work/kernel.raw"
run build --format gzip
gzip -dc "$work/kernel.img" > "$work/kernel.unpacked"
cmp "$work/kernel.raw" "$work/kernel.unpacked"
reject 'runtime none, basic or minimal' --runtime full
reject 'entry symbol' --entry missing_entry
cp "$work/project/kernel.ld" "$work/script.expected"
sed '/__meh_heap_start/s/__meh_heap_start/__missing_heap_start/' "$work/script.expected" > "$work/project/kernel.ld"
reject 'undefined symbol' --runtime minimal
cp "$work/script.expected" "$work/project/kernel.ld"
if [ -z "$linker" ] || [ "$linker" = mld ]; then
 printf '\nMEMORY { }\n' >> "$work/project/kernel.ld"
 reject "unsupported or repeated directive 'MEMORY'" --runtime minimal
 cp "$work/script.expected" "$work/project/kernel.ld"
fi
printf 'int unwanted_native;\n' > "$work/project/foreign.c"
reject 'native C and C++ sources are not available' --runtime minimal
rm "$work/project/foreign.c"
printf '@asm none/amd64 "start.S"\n@unsafe\n@naked\nfn KernelMain() {}\n' > "$work/project/main.meh"
reject 'unsupported scalar function signature' --runtime minimal
test ! -s "$work/tools.log" || { cat "$work/tools.log" >&2; exit 1; }
printf 'Native amd64 freestanding _start: all pipelines, none/minimal modes, custom entry, denied LLVM codegen/inspection and rejection controls pass\n'

#!/bin/sh
set -eu
ulimit -c 0
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?fresh compiler required}; stdlib=${2:-$root/stdlib}
linker=${AMD64_FREESTANDING_LD:?explicit ELF linker required}
clang=${AMD64_FREESTANDING_CC:-/usr/bin/clang}
work=$(mktemp -d "${TMPDIR:-/tmp}/meh-amd64-division.XXXXXX")
cleanup() { result=$?; if [ "$result" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$work"; else printf 'Division artefacts: %s\n' "$work" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
run() { if ! "$@" > "$work/command.log" 2>&1; then cat "$work/command.log" >&2; exit 1; fi; }
fixture="$root/tests/toolchain/fixtures/amd64_division"
mkdir -p "$work/project" "$work/deny"
cp "$fixture/main.meh" "$work/project/"
cp "$root/tests/toolchain/fixtures/amd64_freestanding/kernel.ld" "$work/project/"
sed 's/mehfn.KernelMain/mehfn.division.KernelMain/' "$root/tests/toolchain/fixtures/amd64_freestanding/start.S" > "$work/project/start.S"
cp "$work/project/start.S" "$work/normal-start.S"
ruby - "$fixture/main.meh" "$fixture/driver.c" "$work/driver.c" <<'RUBY'
name=nil;lines=[]
File.readlines(ARGV[0]).each_with_index do |line,index|
 name=$1 if line =~ /\bfn (\w+)/
 lines << "#define LINE_#{name} #{index+1}" if line.match?(/\s[\/%]=?\s/)
end
File.write(ARGV[2],lines.join("\n")+"\n"+File.read(ARGV[1]).sub("#include \"lines.h\"\n",''))
RUBY
cat > "$work/linker" <<'LINK'
#!/bin/sh
for argument; do case "$argument" in */mehc-native.o) cp "$argument" "$AMD64_DIVISION_OBJECT";; esac; done
exec "$AMD64_DIVISION_LINKER" "$@"
LINK
cat > "$work/deny/blocked" <<'DENY'
#!/bin/sh
printf '%s\n' "$0" >> "$AMD64_DIVISION_TOOL_LOG"
exit 97
DENY
chmod +x "$work/linker" "$work/deny/blocked"
for tool in opt llc llvm-as llvm-link llvm-readelf llvm-nm; do ln -s blocked "$work/deny/$tool"; done
export AMD64_DIVISION_LINKER="$linker" AMD64_DIVISION_TOOL_LOG="$work/tools.log" MEH_CACHE_DIR="$work/cache"
build() { env PATH="$work/deny:$PATH" MEH_BACKEND=amd64-native CC="$clang" "$compiler" build "$work/project/main.meh" --stdlib "$stdlib" --target none/amd64 --freestanding --runtime "$1" --linker "$work/linker" --linker-script "$work/project/kernel.ld" --strip never --force -o "$work/kernel"; }
driver() {
 driver_source=${2:-$work/driver.c}
 if [ -n "${AMD64_RAW_RUNNER:-}" ]; then run "$AMD64_RAW_RUNNER" "$1" "$driver_source"
 else run "${CC:-cc}" -std=c11 -O2 -Wall -Wextra -Werror "$driver_source" "$1" -o "$work/check"; run "$work/check"; fi
}
execute() {
 expected=${1:-0}; result=0
 if [ -n "${AMD64_EXECUTABLE_RUNNER:-}" ]; then "$AMD64_EXECUTABLE_RUNNER" "$work/kernel.elf" > "$work/command.log" 2>&1 || result=$?
 else "$work/kernel.elf" > "$work/command.log" 2>&1 || result=$?; fi
 if [ "$result" != "$expected" ]; then cat "$work/command.log" >&2; printf 'Expected exit %s, got %s\n' "$expected" "$result" >&2; exit 1; fi
}
mkdir "$work/hosted"
# Preserve line numbers for the same diagnostic-provider assertions.
sed 's/^@asm.*$//; s/^@unsafe @unchecked.*$//' "$fixture/main.meh" > "$work/hosted/main.meh"
printf '#define MEH_HOSTED 1\n#define DIVISION_SOURCE_SUFFIX "/hosted/main.meh"\n' > "$work/hosted-driver.c"
sed 's/mehfn[.]division[.]/division./g' "$work/driver.c" >> "$work/hosted-driver.c"
for pipeline in legacy local registers; do
 export MEH_AMD64_PIPELINE="$pipeline"
 for mode in basic minimal; do
  export AMD64_DIVISION_OBJECT="$work/$pipeline-$mode.o"
  run build "$mode"; execute; driver "$AMD64_DIVISION_OBJECT"
  # The native fallback works without assembly or C diagnostic providers.
  sed 's/mehfn.division.KernelMain/mehfn.division.LiteralZero/' "$work/normal-start.S" > "$work/project/start.S"
  run build "$mode"; execute 132
  # A strong explicitly supplied assembly provider supersedes the fallback.
  { printf '@asm none/amd64 "trap.S"\n'; cat "$fixture/main.meh"; } > "$work/project/main.meh"
  cp "$fixture/trap.S" "$work/project/trap.S"
  run build "$mode"; execute 86
  cp "$fixture/main.meh" "$work/project/main.meh"; rm "$work/project/trap.S"
  cp "$work/normal-start.S" "$work/project/start.S"
 done
 run env PATH="$work/deny:$PATH" MEH_BACKEND=amd64-native MEH_BACKEND_OBJECT_ONLY=1 "$compiler" build "$work/hosted/main.meh" --stdlib "$stdlib" --target linux/amd64 --runtime full --force -o "$work/division.o"
 driver "$work/division.o" "$work/hosted-driver.c"
done
test ! -s "$work/tools.log"
# Include the generated fatal callee's return address in the stack bound.
stress() {
 printf '@mod division\n@asm none/amd64 "start.S"\nfn KernelMain(a:int64,b:int64) int64 {\n' > "$work/project/main.meh"
 index=0
 while [ "$index" -lt "$1" ]; do printf 'value%s:int64 = %s\n' "$index" "$index" >> "$work/project/main.meh"; index=$((index+1)); done
 printf 'ret a / b }\n' >> "$work/project/main.meh"
}
stress 26; run build minimal
cp "$work/kernel.elf" "$work/expected.elf"
stress 27
if build minimal > "$work/reject.log" 2>&1; then exit 1; fi
grep -Fq 'scalar stack bound' "$work/reject.log"; cmp "$work/expected.elf" "$work/kernel.elf"
cp "$fixture/main.meh" "$work/project/main.meh"
# Unsupported runtime modes must preserve prior output.
cp "$work/kernel.elf" "$work/expected.elf"
if build none > "$work/reject.log" 2>&1; then exit 1; fi
grep -Fq 'checked integer division requires native runtime diagnostics' "$work/reject.log"; cmp "$work/expected.elf" "$work/kernel.elf"
if [ -n "${MEH_TEST_LLVM_COMPILER:-}" ] && [ -n "${AMD64_RAW_OPT:-}" ] && [ -n "${AMD64_RAW_LLC:-}" ]; then
 { printf '#define CHECK_RETURNING_PROVIDER 0\n#define MEH_PRIVATE_ABI 1\n'; cat "$work/driver.c"; } > "$work/reference-driver.c"
 mv "$work/driver.c" "$work/native-driver.c"; mv "$work/reference-driver.c" "$work/driver.c"
 for mode in basic minimal; do
  run env MEH_BACKEND=llvm "$MEH_TEST_LLVM_COMPILER" emit-ir "$work/project/main.meh" --stdlib "$stdlib" --freestanding --runtime "$mode" --target none/amd64 --force -o "$work/reference.ll"
  for optimisation in O0 O2; do
   passes=verify; if [ "$optimisation" = O2 ]; then passes='default<O2>'; fi
   run "$AMD64_RAW_OPT" "--passes=$passes" "$work/reference.ll" -o "$work/reference.bc"
   run "$AMD64_RAW_LLC" "-$optimisation" -filetype=obj -relocation-model=pic "$work/reference.bc" -o "$work/reference.o"
   driver "$work/reference.o"
  done
 done
 printf 'Independent LLVM O0/O2 controls pass in basic/minimal modes\n'
else
 printf 'LLVM comparison not run: set AMD64_RAW_OPT and AMD64_RAW_LLC\n'
fi
printf 'Native amd64 division: three pipelines, automatic fatal providers, strong C/assembly overrides and stack bounds pass\n'

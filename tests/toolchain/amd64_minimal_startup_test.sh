#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?fresh compiler required}; stdlib=${2:-$root/stdlib}
linker=${AMD64_FREESTANDING_LD:?explicit ELF linker required}
clang=${AMD64_FREESTANDING_CC:-/usr/bin/clang}
work=$(mktemp -d "${TMPDIR:-/tmp}/meh-amd64-startup.XXXXXX")
cleanup() { result=$?; if [ "$result" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$work"; else printf 'Startup artefacts: %s\n' "$work" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
run() { if ! "$@" > "$work/command.log" 2>&1; then cat "$work/command.log" >&2; exit 1; fi; }
mkdir "$work/project" "$work/deny"
fixture="$root/tests/toolchain/fixtures/amd64_minimal_startup"
cp "$fixture/main.meh" "$fixture/provider.S" "$work/project/"
sed 's/[.] += 32/. += 4096/' "$root/tests/toolchain/fixtures/amd64_freestanding/kernel.ld" > "$work/heap.ld"
cat > "$work/deny/blocked" <<'DENY'
#!/bin/sh
printf '%s\n' "$0" >> "$AMD64_STARTUP_TOOL_LOG"
exit 97
DENY
chmod +x "$work/deny/blocked"
for tool in clang clang++ opt llc llvm-as llvm-link llvm-mc llvm-objcopy llvm-nm; do ln -s blocked "$work/deny/$tool"; done
export AMD64_STARTUP_TOOL_LOG="$work/tools.log" MEH_CACHE_DIR="$work/cache"
build() { env PATH="$work/deny:$PATH" CC="$clang" MEH_BACKEND=amd64-native "$compiler" build "$work/project/main.meh" --stdlib "$stdlib" --target linux/amd64 --runtime minimal --linker "$linker" --linker-script "$work/heap.ld" --force -o "$work/programme" "$@"; }
execute() {
 expected=$1; result=0
 if [ -n "${AMD64_EXECUTABLE_RUNNER:-}" ]; then "$AMD64_EXECUTABLE_RUNNER" "$work/programme" || result=$?; else "$work/programme" || result=$?; fi
 test "$result" = "$expected" || { printf 'Expected startup exit %s, got %s\n' "$expected" "$result" >&2; exit 1; }
}
for pipeline in legacy local registers; do
 export MEH_AMD64_PIPELINE="$pipeline"
 run build; execute 7
 test -x "$work/programme"; test ! -e "$work/programme.elf"
 cp "$work/programme" "$work/$pipeline"
 # The generated entry must not ask for a C compiler when there are no assets.
 printf 'fn main() {}\n' > "$work/project/main.meh"
 run env PATH="$work/deny:$PATH" CC="$work/deny/clang" MEH_BACKEND=amd64-native "$compiler" build "$work/project/main.meh" --stdlib "$stdlib" --target linux/amd64 --runtime minimal --linker "$linker" --linker-script "$work/heap.ld" --force -o "$work/programme"
 execute 0
 cp "$fixture/main.meh" "$work/project/main.meh"
done
ruby - "$work" <<'RUBY'
%w[legacy local registers].each do |pipeline|
 data=File.binread(File.join(ARGV[0],pipeline))
 abort 'not an ELF64 executable' unless data[0,6]=="\x7fELF\x02\x01" && data[16,2].unpack('v')[0]==2
 entry=data[24,8].unpack('Q<')[0]; offset=data[32,8].unpack('Q<')[0]
 count=data[56,2].unpack('v')[0]; width=data[54,2].unpack('v')[0]; executable_entry=false
 count.times do |i|
  header=data[offset+i*width,width]; kind,flags=header.unpack('V2')
  abort 'unexpected dynamic loader' if [2,3].include?(kind)
  abort 'writable executable segment' if kind==1 && flags&3==3
  if kind==1 && flags&1==1
   address=header[16,8].unpack('Q<')[0]; size=header[40,8].unpack('Q<')[0]
   executable_entry ||= entry>=address && entry<address+size
  end
 end
 abort 'entry outside executable mapping' unless executable_entry
end
RUBY
reject() {
 expected=$1; shift
 printf 'preserve output\n' > "$work/programme"; cp "$work/programme" "$work/expected"
 if build "$@" > "$work/reject.log" 2>&1; then cat "$work/reject.log" >&2; exit 1; fi
 grep -Fq "$expected" "$work/reject.log" || { cat "$work/reject.log" >&2; exit 1; }
 cmp "$work/expected" "$work/programme"
}
reject 'requires --linker-script' --linker-script ''
reject 'linker script does not exist' --linker-script "$work/missing.ld"
reject 'does not support entry' --entry other
reject 'does not support entry' --format elf
reject 'does not support entry' --static-runtime --static-stdlib
reject 'currently require Linux scalar code' --stdlib "$stdlib" --linker-script "$work/heap.ld" --runtime auto
# Invalid heap contracts fail linking and preserve the existing destination.
sed 's/__meh_heap_start = [.]\;//; s/__meh_heap_end = [.]\;//' "$work/heap.ld" > "$work/missing-bounds.ld"
reject 'requires linker symbols' --linker-script "$work/missing-bounds.ld"
# Heap exhaustion and nil dereferences reach the native fatal provider.
sed 's/[.] += 4096/. += 0/' "$work/heap.ld" > "$work/empty.ld"
run build --linker-script "$work/empty.ld"; execute 132
printf 'class Box { value:int64 }\nfn main() int64 { p:Box = nil; ret p.value }\n' > "$work/project/main.meh"
run build; execute 132
printf 'fn quotient(a:int64,b:int64) int64 { ret a / b }\nfn main() int64 { ret quotient(84,0) }\n' > "$work/project/main.meh"
run build; execute 132
test ! -s "$work/tools.log"
if [ -n "${MEH_TEST_LLVM_COMPILER:-}" ] && [ -n "${AMD64_RAW_OPT:-}" ] && [ -n "${AMD64_RAW_LLC:-}" ]; then
 sed 's/fn main()/fn KernelMain()/' "$fixture/main.meh" > "$work/project/reference.meh"
 run env MEH_BACKEND=llvm "$MEH_TEST_LLVM_COMPILER" emit-ir "$work/project/reference.meh" --stdlib "$stdlib" --target linux/amd64 --freestanding --runtime minimal --force -o "$work/reference.ll"
 for optimisation in O0 O2; do
  passes=verify; if [ "$optimisation" = O2 ]; then passes='default<O2>'; fi
  run "$AMD64_RAW_OPT" "--passes=$passes" "$work/reference.ll" -o "$work/reference.bc"
  run "$AMD64_RAW_LLC" "-$optimisation" -filetype=obj -relocation-model=pic "$work/reference.bc" -o "$work/reference.o"
  if [ -n "${AMD64_RAW_RUNNER:-}" ]; then run "$AMD64_RAW_RUNNER" "$work/reference.o" "$fixture/driver.c"
  else run "${CC:-cc}" -std=c11 -O2 -Wall -Wextra -Werror "$fixture/driver.c" "$work/reference.o" -o "$work/control"; run "$work/control"; fi
 done
fi
printf 'Native amd64 minimal startup: generated entry, heap lifetime, ELF output, tool admission and failure controls pass\n'

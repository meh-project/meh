#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?fresh compiler required}; stdlib=${2:-$root/stdlib}
linker=${AMD64_FREESTANDING_LD:?explicit ELF linker required}
clang=${AMD64_FREESTANDING_CC:-/usr/bin/clang}
work=$(mktemp -d "${TMPDIR:-/tmp}/meh-amd64-heap.XXXXXX")
cleanup() { result=$?; if [ "$result" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$work"; else printf 'Heap artefacts: %s\n' "$work" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
run() {
 if "$@" > "$work/command.log" 2>&1; then return; else
  result=$?; printf 'Heap command failed (exit %s): %s\n' "$result" "$*" >&2
  cat "$work/command.log" >&2; exit "$result"
 fi
}
mkdir "$work/project" "$work/deny"
cp "$root/tests/toolchain/fixtures/amd64_heap_classes/main.meh" "$work/project/"
cp "$root/tests/toolchain/fixtures/amd64_freestanding/start.S" "$work/project/"
sed 's/[.] += 32/. += 65536/' "$root/tests/toolchain/fixtures/amd64_freestanding/kernel.ld" > "$work/project/kernel.ld"
cat > "$work/linker" <<'LINK'
#!/bin/sh
for argument; do case "$argument" in */mehc-native.o) cp "$argument" "$AMD64_HEAP_OBJECT";; esac; done
exec "$AMD64_HEAP_LINKER" "$@" "$AMD64_HEAP_PROVIDER"
LINK
chmod +x "$work/linker"
cat > "$work/deny/blocked" <<'DENY'
#!/bin/sh
printf '%s\n' "$0" >> "$AMD64_HEAP_TOOL_LOG"
exit 97
DENY
chmod +x "$work/deny/blocked"
for tool in opt llc llvm-as llvm-link; do ln -s blocked "$work/deny/$tool"; done
export AMD64_HEAP_LINKER="$linker" AMD64_HEAP_TOOL_LOG="$work/tools.log" MEH_CACHE_DIR="$work/cache"
driver() {
 if [ -n "${AMD64_RAW_RUNNER:-}" ]; then run "$AMD64_RAW_RUNNER" "$1" "$2"
 else run "${CC:-cc}" -std=c11 -O2 -Wall -Wextra -Werror -pthread "$2" "$1" -o "$work/check"; run "$work/check"; fi
}
for override in 0 1; do
 printf '#define HEAP_OVERRIDE %s\n#define HEAP_HOST_DRIVER 1\n' "$override" > "$work/driver.c"
 cat "$root/tests/toolchain/fixtures/amd64_heap_classes/driver.c" >> "$work/driver.c"
 run "$clang" -target x86_64-unknown-linux-gnu -std=c11 -O2 -Wall -Wextra -Werror -ffreestanding -fno-stack-protector -DHEAP_OVERRIDE="$override" -c "$root/tests/toolchain/fixtures/amd64_heap_classes/driver.c" -o "$work/provider.o"
 export AMD64_HEAP_PROVIDER="$work/provider.o"
 for pipeline in legacy local registers; do
  export AMD64_HEAP_OBJECT="$work/$pipeline.o"
  run env PATH="$work/deny:$PATH" MEH_BACKEND=amd64-native MEH_AMD64_PIPELINE="$pipeline" CC="$clang" "$compiler" build "$work/project/main.meh" --stdlib "$stdlib" --target none/amd64 --freestanding --runtime minimal --linker "$work/linker" --linker-script "$work/project/kernel.ld" --strip never --force -o "$work/kernel"
  if [ -n "${AMD64_EXECUTABLE_RUNNER:-}" ]; then run "$AMD64_EXECUTABLE_RUNNER" "$work/kernel.elf"; else run "$work/kernel.elf"; fi
  driver "$work/$pipeline.o" "$work/driver.c"
 done
done
test ! -s "$work/tools.log"
# A nil field store must evaluate its RHS before the diagnostic. The provider
# checks the source basename, line and witness before exiting successfully.
cp "$root/tests/toolchain/fixtures/amd64_heap_classes/nil.meh" "$work/project/nil.meh"
printf '#define HEAP_OVERRIDE 1\n#define HEAP_NIL_CHECK 1\n#define HEAP_HOST_DRIVER 1\n' > "$work/nil-driver.c"
cat "$root/tests/toolchain/fixtures/amd64_heap_classes/driver.c" >> "$work/nil-driver.c"
run "$clang" -target x86_64-unknown-linux-gnu -std=c11 -O2 -Wall -Wextra -Werror -ffreestanding -fno-stack-protector -DHEAP_NIL_CHECK=1 -c "$root/tests/toolchain/fixtures/amd64_heap_classes/driver.c" -o "$work/provider.o"
for pipeline in legacy local registers; do
 export AMD64_HEAP_OBJECT="$work/nil.o"
 run env PATH="$work/deny:$PATH" MEH_BACKEND=amd64-native MEH_AMD64_PIPELINE="$pipeline" CC="$clang" "$compiler" build "$work/project/nil.meh" --stdlib "$stdlib" --target none/amd64 --freestanding --runtime minimal --linker "$work/linker" --linker-script "$work/project/kernel.ld" --strip never --force -o "$work/kernel"
 if [ -n "${AMD64_EXECUTABLE_RUNNER:-}" ]; then run "$AMD64_EXECUTABLE_RUNNER" "$work/kernel.elf"; else run "$work/kernel.elf"; fi
 driver "$work/nil.o" "$work/nil-driver.c"
done
test ! -s "$work/tools.log"
if [ -n "${AMD64_RAW_OPT:-}" ] && [ -n "${AMD64_RAW_LLC:-}" ]; then
 for fixture in main nil; do
  source_driver="$work/driver.c"; if [ "$fixture" = nil ]; then source_driver="$work/nil-driver.c"; fi
  run env MEH_BACKEND=llvm "$compiler" emit-ir "$work/project/$fixture.meh" --stdlib "$stdlib" --freestanding --runtime minimal --target linux/amd64 --force -o "$work/reference.ll"
  for optimisation in O0 O2; do
  passes=verify; if [ "$optimisation" = O2 ]; then passes='default<O2>'; fi
  run "$AMD64_RAW_OPT" "--passes=$passes" "$work/reference.ll" -o "$work/reference.bc"
  run "$AMD64_RAW_LLC" "-$optimisation" -filetype=obj -relocation-model=pic "$work/reference.bc" -o "$work/reference.o"
  driver "$work/reference.o" "$source_driver"
  done
 done
fi
ruby - "$work/project" <<'RUBY'
fixtures = {
 'manual-initialisers'=>["@manual\n@mod manualinit\nclass Box { value:int64; fn init() { self.value=7 } }\n@auto @unsafe fn KernelMain() int64 { p = new Box; ret p.value }",'native class initialisers require automatic ownership and no result'],
 'borrowed-initialisers'=>["class Arg { value:int64 }\nclass Box { value:int64; fn init(arg:borrow[Arg]) { self.value=arg.value } }\nfn KernelMain() int64 { a=new Arg; p=new Box(a); ret p.value }",'native class initialisers with borrowed managed parameters require argument lifetime support'],
 'destructors'=>["class Box { value:int64; fn deinit() {} }\n@unsafe fn KernelMain() int64 { p = new Box; ret p.value }",'native heap classes require data fields without destructors or unsupported ownership qualifiers'],
 'borrowed-receiver-arguments'=>["class Box { value:int64; fn View(value:int64) borrow(self) Box { ret self } }\nfn KernelMain() int64 { p=new Box; p.View(1); ret 0 }",'native borrowed-receiver methods with arguments require receiver lifetime support'],
 'managed'=>["class Box { value:string }\n@unsafe fn KernelMain() int64 { p = new Box; ret int64(rawAddr(p)) }",'minimal freestanding runtime supports only data-only class and struct fields'],
 'manual'=>["class Box { value:int64 }\n@manual @unsafe fn KernelMain() int64 { p = new Box; free(p); ret 0 }",'native heap classes require automatic ownership'],
 'signature'=>["class Box { value:int64 }\nfn Produce(p:Box) borrow(p) Box { ret new Box }\nfn KernelMain() int64 { ret 0 }","borrowed result must return its source parameter 'p'"],
 'bare'=>["class Box { value:int64 }\nfn Bare(p:borrow[Box]) borrow Box { ret p }\nfn KernelMain() int64 { ret 0 }",'native borrowed class results require a named source parameter'],
 'manual-call'=>["class Box { value:int64 }\n@manual fn Consume(p:Box) {}\nfn KernelMain() int64 { ret 0 }",'native class calls require automatic ownership'],
}
fixtures.each do |name,(source,message)|
 File.write(File.join(ARGV[0],name+'.meh'),source+"\n")
 File.write(File.join(ARGV[0],name+'.error'),message)
end
RUBY
for pipeline in legacy local registers; do
 for fixture in manual-initialisers borrowed-initialisers destructors borrowed-receiver-arguments managed manual signature bare manual-call; do
  if env PATH="$work/deny:$PATH" MEH_BACKEND=amd64-native MEH_AMD64_PIPELINE="$pipeline" CC="$clang" "$compiler" build "$work/project/$fixture.meh" --stdlib "$stdlib" --target none/amd64 --freestanding --runtime minimal --linker "$work/linker" --linker-script "$work/project/kernel.ld" --strip never --force -o "$work/rejected" > "$work/reject.log" 2>&1; then
   printf 'Unexpectedly accepted heap case: %s\n' "$fixture" >&2; exit 1
  fi
  grep -Fq -f "$work/project/$fixture.error" "$work/reject.log" || { cat "$work/reject.log" >&2; exit 1; }
 done
done
test ! -s "$work/tools.log"
printf 'Native amd64 heap classes: scalar layouts, aliases, moves, temporary owners, scope cleanup and rejection controls pass\n'

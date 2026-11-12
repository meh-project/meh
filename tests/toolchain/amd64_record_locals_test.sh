#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?fresh compiler required}; stdlib=${2:-$root/stdlib}
linker=${AMD64_FREESTANDING_LD:?explicit ELF linker required}
clang=${AMD64_FREESTANDING_CC:-/usr/bin/clang}
work=$(mktemp -d "${TMPDIR:-/tmp}/meh-amd64-records.XXXXXX")
cleanup() { result=$?; if [ "$result" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$work"; else printf 'Record artefacts: %s\n' "$work" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
run() { if ! "$@" > "$work/command.log" 2>&1; then cat "$work/command.log" >&2; exit 1; fi; }
fixture="$root/tests/toolchain/fixtures/amd64_record_locals"
record_provider=none
mkdir -p "$work/project" "$work/deny/bin"
cp "$fixture/owned-provider.S" "$fixture/owned-provider-darwin.s" "$fixture/owned-fields-provider.S" "$fixture/owned-fields-provider-darwin.s" "$fixture/lifetimes-provider.S" "$fixture/lifetimes-provider-darwin.s" "$work/project/"
cp "$root/tests/toolchain/fixtures/amd64_freestanding/start.S" "$work/project/"
# Record values use frame homes and need no heap symbols or runtime provider.
sed 's/__meh_heap_start = [.]\;//; s/__meh_heap_end = [.]\;//' "$root/tests/toolchain/fixtures/amd64_freestanding/kernel.ld" > "$work/project/kernel.ld"
cat > "$work/linker" <<'LINK'
#!/bin/sh
for argument; do case "$argument" in */mehc-native.o) cp "$argument" "$AMD64_RECORD_OBJECT";; esac; done
if [ -n "${AMD64_RECORD_FOREIGN_PROVIDER:-}" ]; then set -- "$@" "$AMD64_RECORD_FOREIGN_PROVIDER"; fi
exec "$AMD64_RECORD_LINKER" "$@"
LINK
chmod +x "$work/linker"
run "$clang" --target=x86_64-unknown-none-elf -c "$fixture/owned-provider.S" -o "$work/owned-provider.o"
run "$clang" --target=x86_64-unknown-none-elf -c "$fixture/owned-fields-provider.S" -o "$work/owned-fields-provider.o"
run "$clang" --target=x86_64-unknown-none-elf -c "$fixture/lifetimes-provider.S" -o "$work/lifetimes-provider.o"
run "$clang" --target=x86_64-unknown-none-elf -ffreestanding -fno-stack-protector -O2 -c "$fixture/foreign-provider.c" -o "$work/foreign-provider.o"
run "$clang" --target=x86_64-unknown-none-elf -ffreestanding -fno-stack-protector -O2 -c "$fixture/addresses-provider.c" -o "$work/addresses-provider.o"
run "$clang" --target=x86_64-unknown-none-elf -ffreestanding -fno-stack-protector -O2 -c "$fixture/addresses-narrow-provider.c" -o "$work/addresses-narrow-provider.o"
cat > "$work/deny/bin/blocked" <<'DENY'
#!/bin/sh
printf '%s\n' "$0" >> "$AMD64_RECORD_TOOL_LOG"
exit 97
DENY
chmod +x "$work/deny/bin/blocked"
for tool in opt llc llvm-as llvm-link llvm-readelf llvm-nm; do ln -s blocked "$work/deny/bin/$tool"; done
export AMD64_RECORD_LINKER="$linker" AMD64_RECORD_TOOL_LOG="$work/tools.log" MEH_CACHE_DIR="$work/cache"
build() { env PATH="$work/deny/bin:$PATH" MEH_BACKEND=amd64-native CC="$clang" "$compiler" build "$work/project/main.meh" --stdlib "$stdlib" --target none/amd64 --freestanding --runtime basic --linker "$work/linker" --linker-script "$work/project/kernel.ld" --strip never --force -o "$work/kernel" "$@"; }
execute() { if [ -n "${AMD64_EXECUTABLE_RUNNER:-}" ]; then run "$AMD64_EXECUTABLE_RUNNER" "$work/kernel.elf"; else run "$work/kernel.elf"; fi; }
driver() {
 if [ "$(basename "$2")" = addresses-owned-driver.c ] || [ "$(basename "$2")" = addresses-parameters-driver.c ] || [ "$(basename "$2")" = addresses-temporaries-driver.c ] || [ "$(basename "$2")" = owned-fields-driver.c ] || [ "$(basename "$2")" = owned-lifetimes-driver.c ]; then
  if [ "$(basename "$2")" = owned-fields-driver.c ]; then
   run "$linker" -r "$1" "$work/owned-provider.o" "$work/owned-fields-provider.o" -o "$work/owned-driver.o"
  elif [ "$(basename "$2")" = owned-lifetimes-driver.c ]; then
   run "$linker" -r "$1" "$work/owned-provider.o" "$work/lifetimes-provider.o" -o "$work/owned-driver.o"
  else
   run "$linker" -r "$1" "$work/owned-provider.o" -o "$work/owned-driver.o"
  fi
  set -- "$work/owned-driver.o" "$2"
 fi
 case "$(basename "$2")" in
  foreign-driver.c|addresses-driver.c|addresses-narrow-driver.c)
   corpus_driver=$(basename "$2" -driver.c)
   cat "$fixture/$corpus_driver-provider.c" "$2" > "$work/$corpus_driver-driver.c"
   set -- "$1" "$work/$corpus_driver-driver.c"
  ;;
 esac
 if [ "$record_provider" = minimal ]; then
  cat "$fixture/minimal-provider.c" "$2" > "$work/driver-source.c"
  set -- "$1" "$work/driver-source.c"
 fi
 if [ -n "${AMD64_RAW_RUNNER:-}" ]; then run "$AMD64_RAW_RUNNER" "$1" "$2"
 else run "${CC:-cc}" -std=c11 -O2 -Wall -Wextra -Werror "$2" "$1" -o "$work/driver"; run "$work/driver"
 fi
}
for pipeline in legacy local registers; do
 export MEH_AMD64_PIPELINE="$pipeline"
 for corpus in main plain temporary temporary-pure narrow narrow-pure equality equality-pure c-bool nested arguments arguments-basic nested-arguments results results-narrow foreign addresses addresses-narrow addresses-owned addresses-parameters addresses-temporaries owned-fields owned-lifetimes; do
  unset AMD64_RECORD_FOREIGN_PROVIDER
  case "$corpus" in foreign|addresses|addresses-narrow) export AMD64_RECORD_FOREIGN_PROVIDER="$work/$corpus-provider.o";; esac
  cp "$fixture/$corpus.meh" "$work/project/main.meh"
  export AMD64_RECORD_OBJECT="$work/$pipeline-$corpus.o"
  run build; execute
  cp "$work/kernel.elf" "$work/$pipeline-$corpus.elf"
  source="$fixture/driver.c"; if [ "$corpus" != main ]; then source="$fixture/$corpus-driver.c"; fi
  driver "$work/$pipeline-$corpus.o" "$source"
  cp "$work/command.log" "$work/$pipeline-$corpus-driver.log"
 done
done
unset AMD64_RECORD_FOREIGN_PROVIDER
export AMD64_RECORD_OBJECT="$work/control.o"
rejections=0
reject() {
 expected=$1; shift
 cp "$work/kernel.elf" "$work/expected"
 if build "$@" > "$work/reject.log" 2>&1; then cat "$work/reject.log" >&2; exit 1; fi
 grep -Eq "$expected" "$work/reject.log" || { cat "$work/reject.log" >&2; exit 1; }
 cmp "$work/expected" "$work/kernel.elf"
 rejections=$((rejections+1)); cp "$work/reject.log" "$work/reject-$rejections.log"
}
for field in 'value:string' 'value:[]int64'; do
 printf '@asm none/amd64 "start.S"\nstruct Pair { x:int64 }\nstruct Bad { %s }\nfn KernelMain() int64 { _ = (new Bad); ret 0 }\n' "$field" > "$work/project/main.meh"
 reject 'record fields require|plain scalar or nested aggregate'
done
cp "$fixture/main.meh" "$work/project/main.meh"
reject 'supported analysed scalar|analysed supported scalar' --runtime minimal
reject 'supported analysed scalar|analysed supported scalar' --runtime none
cp "$fixture/temporary.meh" "$work/project/main.meh"
reject 'unsupported expression' --runtime minimal
reject 'unsupported expression' --runtime none
cp "$fixture/narrow.meh" "$work/project/main.meh"
reject 'supported analysed scalar|analysed supported scalar' --runtime minimal
reject 'supported analysed scalar|analysed supported scalar' --runtime none
for types in int8:int64 uint16:uint64 float32:float64; do
 field=${types%:*}; parameter=${types#*:}
 for form in constructor assignment; do
  body='_ = new Bad{value:seed}'
  if [ "$form" = assignment ]; then body='p = new Bad; p.value = seed'; fi
  printf '@asm none/amd64 "start.S"\nstruct Bad { value:%s }\nfn Wrong(seed:%s) int64 { %s; ret 0 }\nfn KernelMain() int64 { ret Wrong(1) }\n' "$field" "$parameter" "$body" > "$work/project/main.meh"
  reject 'field .* requires|cannot assign'
 done
done
for field in 'value:string' 'value:[]int64'; do
 printf '@asm none/amd64 "start.S"\nstruct Pair { x:int64 }\nstruct Bad { %s }\nfn KernelMain() int64 { p = new Bad; ret 0 }\n' "$field" > "$work/project/main.meh"
 reject 'record fields require|plain scalar or nested aggregate' --runtime basic
done
printf '@asm none/amd64 "start.S"\nstruct Pair { x:int64 }\nfn KernelMain() int64 { p:Pair; ret p.x }\n' > "$work/project/main.meh"
reject 'record local requires a constructor or local copy'
printf '@asm none/amd64 "start.S"\nstruct Pair { x:int64 }\nstruct Outer { pair:Pair }\n@manual fn Read(p:Outer) int64 { ret p.pair.x }\nfn KernelMain() int64 { p = new Outer; ret Read(p) }\n' > "$work/project/main.meh"
reject 'record parameters require ordinary plain value semantics'
for ownership in borrow take; do
 printf '@asm none/amd64 "start.S"\nstruct Pair { x:int64 }\nfn Read(p:%s[Pair]) int64 { ret p.x }\nfn KernelMain() int64 { ret 0 }\n' "$ownership" > "$work/project/main.meh"
 reject 'record values require a nonempty plain struct without methods in freestanding basic mode'
done
printf '@asm none/amd64 "start.S"\nstruct Pair { x:int64 }\n@manual fn Read(p:Pair) int64 { ret p.x }\nfn KernelMain() int64 { ret 0 }\n' > "$work/project/main.meh"
reject 'record parameters require ordinary plain value semantics'
printf '@asm none/amd64 "start.S"\nstruct Wide {\n' > "$work/project/main.meh"
index=0; while [ "$index" -lt 10 ]; do printf ' field%s:int64\n' "$index" >> "$work/project/main.meh"; index=$((index+1)); done
printf '}\nfn Read(p:Wide) int64 { ret p.field0 }\nfn KernelMain() int64 { p = new Wide; ret Read(p) }\n' >> "$work/project/main.meh"
reject 'expression exceeds the scalar frame bound'
printf '@asm none/amd64 "start.S"\nstruct Pair { x:int64; y:int64 }\nstruct Inner { pair:Pair; a:int64; b:int64 }\nstruct Outer { inner:Inner }\nfn Equal(p:Outer,q:Outer) bool { ret p == q }\nfn KernelMain() int64 { ret int64(Equal(new Outer,new Outer)) }\n' > "$work/project/main.meh"
reject 'generated call chain exceeds the scalar stack bound'
printf '@asm none/amd64 "start.S"\nstruct Pair { x:int64 }\nfn Make() Pair,int64 { ret new Pair,0 }\nfn KernelMain() int64 { ret 0 }\n' > "$work/project/main.meh"
reject 'unsupported scalar function signature'
printf '@asm none/amd64 "start.S"\nstruct Pair { x:int64 }\nfn View(value:Pair) borrow(value) Pair { ret value }\nfn KernelMain() int64 { ret 0 }\n' > "$work/project/main.meh"
reject 'borrowed record results require their separate lifetime ABI'
printf '@asm none/amd64 "start.S"\nstruct Pair { x:int64 }\nfn Make(n:int64) Pair { if n == 0 { ret new Pair }; ret Make(n-1) }\nfn KernelMain() int64 { ret 0 }\n' > "$work/project/main.meh"
reject 'recursive|cycle'
printf '@asm none/amd64 "start.S"\nstruct Wide {\n' > "$work/project/main.meh"
index=0; while [ "$index" -lt 31 ]; do printf ' field%s:int64\n' "$index" >> "$work/project/main.meh"; index=$((index+1)); done
printf '}\nfn Make() Wide { ret new Wide }\nfn KernelMain() int64 { ret 0 }\n' >> "$work/project/main.meh"
reject 'record fields exceed the scalar frame bound'
for shape in union variant; do
 declaration='union Choice { number:int64; bits:uint64 }'
 if [ "$shape" = variant ]; then declaration='variant Choice { Value(number:int64); Empty }'; fi
 for nesting in direct nested; do
  result=Choice; outer=''
  if [ "$nesting" = nested ]; then result=Outer; outer='struct Outer { choice:Choice }'; fi
  printf '@asm none/amd64 "start.S"\n%s\n%s\nfn Copy(value:%s) %s { ret value }\nfn KernelMain() int64 { ret 0 }\n' "$declaration" "$outer" "$result" "$result" > "$work/project/main.meh"
  reject 'owned results require plain scalar or nested plain record storage'
 done
done
printf '@asm none/amd64 "start.S"\nstruct Pair { x:int64 }\nstruct Outer { pair:Pair }\nfn Empty() Outer? { ret (nil) }\nfn KernelMain() int64 { ret 0 }\n' > "$work/project/main.meh"
reject 'return value 1 must be struct Outer, got nil'
printf '@asm none/amd64 "start.S"\nstruct Pair { x:int64 }\nstruct Outer { pair:Pair }\n@unsafe fn KernelMain() int64 { ret int64(rawAddr(new Outer)) }\n' > "$work/project/main.meh"
reject "rawAddr requires a flat record local"
printf '@asm none/amd64 "start.S"\nstruct Pair { x:int64 }\nmut Global:Pair\nfn KernelMain() int64 { ret 0 }\n' > "$work/project/main.meh"
reject 'module global requires int64, uint64 or bool'
printf '@asm none/amd64 "start.S"\nstruct Big {\n' > "$work/project/main.meh"
index=0; while [ "$index" -lt 31 ]; do printf ' field%s:int64\n' "$index" >> "$work/project/main.meh"; index=$((index+1)); done
printf '}\nfn KernelMain() int64 { p = new Big; ret p.field0 }\n' >> "$work/project/main.meh"
reject 'record fields exceed the scalar frame bound'
printf '@asm none/amd64 "start.S"\nstruct Wide {\n' > "$work/project/main.meh"
index=0; while [ "$index" -lt 16 ]; do printf ' field%s:int64\n' "$index" >> "$work/project/main.meh"; index=$((index+1)); done
printf '}\nfn KernelMain() int64 { p = new Wide{' >> "$work/project/main.meh"
index=0; while [ "$index" -lt 16 ]; do if [ "$index" != 0 ]; then printf ',' >> "$work/project/main.meh"; fi; printf 'field%s:1' "$index" >> "$work/project/main.meh"; index=$((index+1)); done
printf '}; ret p.field0 }\n' >> "$work/project/main.meh"
reject 'expression exceeds the scalar frame bound'
printf '@asm none/amd64 "start.S"\nstruct Wide {\n' > "$work/project/main.meh"
index=0; while [ "$index" -lt 16 ]; do printf ' field%s:int64\n' "$index" >> "$work/project/main.meh"; index=$((index+1)); done
printf '}\nfn KernelMain() int64 { ret int64((new Wide) == (new Wide)) }\n' >> "$work/project/main.meh"
reject 'expression exceeds the scalar frame bound'
printf '@asm none/amd64 "start.S"\nstruct Pair { x:int64 }\nstruct Other { x:int64 }\nfn KernelMain() int64 { ret int64((new Pair) == (new Other)) }\n' > "$work/project/main.meh"
reject 'same plain type|cannot compare|incompatible'
printf '@asm none/amd64 "start.S"\nstruct Pair { x:string }\nstruct Bad { value:Pair }\nfn KernelMain() int64 { ret int64((new Bad) == (new Bad)) }\n' > "$work/project/main.meh"
reject 'record fields require|plain scalar or nested aggregate'
printf '@asm none/amd64 "start.S"\nstruct Pair { x:int64 }\nfn KernelMain() int64 { ret int64((new Pair) == (new Pair)) }\n' > "$work/project/main.meh"
reject 'supported analysed scalar|analysed supported scalar' --runtime minimal
reject 'supported analysed scalar|analysed supported scalar' --runtime none
printf '@asm none/amd64 "start.S"\nstruct Pair { x:int64; y:int64 }\nfn KernelMain() int64 { ret ' > "$work/project/main.meh"
index=0; while [ "$index" -lt 32 ]; do printf '(new Pair{x:1,y:' >> "$work/project/main.meh"; index=$((index+1)); done
printf '0' >> "$work/project/main.meh"
index=0; while [ "$index" -lt 32 ]; do printf '}).x' >> "$work/project/main.meh"; index=$((index+1)); done
printf ' }\n' >> "$work/project/main.meh"
reject 'expression exceeds the scalar frame bound'
for pair in 'new Pair{x:7}|5' '5|new Pair{x:7}' 'new Pair{x:7}|new Other{x:9}'; do
 first=${pair%%|*}; second=${pair#*|}
 printf '@asm none/amd64 "start.S"\nstruct Pair { x:int64 }\nstruct Other { x:int64 }\nfn Mixed(flag:bool) int64 { if flag { p = %s } else { p = %s }; _ = p; ret 0 }\nfn KernelMain() int64 { ret Mixed(false) }\n' "$first" "$second" > "$work/project/main.meh"
 reject 'incompatible branch declaration'
done
for field in 'value:string' 'value:[]int64'; do
 printf '@asm none/amd64 "start.S"\nstruct Inner { %s }\nstruct Outer { inner:Inner }\nfn KernelMain() int64 { p = new Outer; ret 0 }\n' "$field" > "$work/project/main.meh"
 reject 'record fields require|plain scalar or nested aggregate'
done
printf '@asm none/amd64 "start.S"\nstruct Cycle { value:Cycle }\nfn KernelMain() int64 { p:Cycle; ret 0 }\n' > "$work/project/main.meh"
reject 'recursive record layout|recursively contains itself'
printf '@asm none/amd64 "start.S"\nstruct Wide {\n' > "$work/project/main.meh"
index=0; while [ "$index" -lt 16 ]; do printf ' field%s:int64\n' "$index" >> "$work/project/main.meh"; index=$((index+1)); done
printf '}\nstruct Outer { left:Wide; right:Wide }\nfn KernelMain() int64 { p = new Outer; ret 0 }\n' >> "$work/project/main.meh"
reject 'record fields exceed the scalar frame bound'
printf '@asm none/amd64 "start.S"\nstruct Pair { x:int64 }\nstruct Outer { pair:Pair }\n@unsafe fn View(p:Outer) uint64 { ret rawAddr(p) }\nfn KernelMain() int64 { ret 0 }\n' > "$work/project/main.meh"
reject 'parameter addresses require flat record arguments|rawAddr requires a flat record local'
for form in nested; do
 source='struct Pair { x:int64 }'
 body='@unsafe fn View(p:Pair) uint64 { ret rawAddr(p) }'
 if [ "$form" = nested ]; then
  source="$source
struct Outer { pair:Pair }"
  body='@unsafe fn View() uint64 { p = new Outer; ret rawAddr(p) }'
 fi
 printf '@asm none/amd64 "start.S"\n%s\n%s\nfn KernelMain() int64 { ret 0 }\n' "$source" "$body" > "$work/project/main.meh"
 reject 'rawAddr requires a flat record local'
done
printf '@asm none/amd64 "start.S"\nstruct Wide {\n' > "$work/project/main.meh"
index=0; while [ "$index" -lt 16 ]; do printf ' field%s:int64\n' "$index" >> "$work/project/main.meh"; index=$((index+1)); done
printf '}\n@unsafe fn KernelMain() int64 { p = new Wide; ret int64(rawAddr(p)) }\n' >> "$work/project/main.meh"
reject 'addressable record storage exceeds the scalar frame bound'
test ! -s "$work/tools.log" || { cat "$work/tools.log" >&2; exit 1; }
if [ -n "${AMD64_RAW_OPT:-}" ] && [ -n "${AMD64_RAW_LLC:-}" ]; then
 mkdir -p "$work/llvm/basic" "$work/llvm/minimal"
 for corpus in main plain temporary temporary-pure narrow narrow-pure equality equality-pure c-bool nested arguments arguments-basic nested-arguments results results-narrow basic-lifetimes basic-results foreign addresses addresses-narrow addresses-owned addresses-parameters addresses-temporaries owned-fields owned-lifetimes; do
  cp "$fixture/$corpus.meh" "$work/project/main.meh"
  modes=basic
  case "$corpus" in nested|arguments|nested-arguments|foreign) modes='basic minimal';; esac
  for reference_runtime in $modes; do
   stem="$work/llvm/$reference_runtime/$corpus"
   run env MEH_BACKEND=llvm "$compiler" emit-ir "$work/project/main.meh" --stdlib "$stdlib" --freestanding --runtime "$reference_runtime" --target linux/amd64 --force -o "$stem.ll"
   if [ "$reference_runtime" = basic ] && grep -Eq 'runtimeRawAlloc|runtimeRawFree|__meh_heap_' "$stem.ll"; then
    printf 'Basic record IR depends on heap storage: %s\n' "$corpus" >&2; exit 1
   fi
   run "$AMD64_RAW_OPT" '--passes=default<O2>' "$stem.ll" -o "$stem.bc"
   run "$AMD64_RAW_LLC" -filetype=obj -relocation-model=pic "$stem.bc" -o "$stem.o"
   source="$fixture/driver.c"; if [ "$corpus" != main ]; then source="$fixture/$corpus-driver.c"; fi
   record_provider=none; if [ "$reference_runtime" = minimal ]; then record_provider=minimal; fi
   driver "$stem.o" "$source"
   cp "$work/command.log" "$work/llvm-$reference_runtime-$corpus-driver.log"
   if [ "$corpus" = basic-results ] || [ "$corpus" = addresses ] || [ "$corpus" = addresses-narrow ] || [ "$corpus" = addresses-owned ] || [ "$corpus" = addresses-parameters ] || [ "$corpus" = addresses-temporaries ] || [ "$corpus" = owned-fields ] || [ "$corpus" = owned-lifetimes ]; then
    # Keep forwarding calls intact: optimisation must not hide frame escapes.
    run "$AMD64_RAW_OPT" -passes=verify "$stem.ll" -o "$stem-unoptimised.bc"
    run "$AMD64_RAW_LLC" -O0 -filetype=obj -relocation-model=pic "$stem-unoptimised.bc" -o "$stem-unoptimised.o"
    driver "$stem-unoptimised.o" "$source"
    cp "$work/command.log" "$work/llvm-$reference_runtime-$corpus-unoptimised-driver.log"
   fi
  done
 done
fi
# Optional hosted control uses the production provider/link pipeline.
if [ -n "${AMD64_HOSTED_LLVM_RUNNER:-}" ]; then
 mkdir -p "$work/hosted"
 sed '/^@asm none\/amd64 /d' "$fixture/foreign.meh" > "$work/hosted/main.meh"
 printf '\nextern fn exit(code:int64)\nfn main() { exit(KernelMain()) }\n' >> "$work/hosted/main.meh"
 cp "$fixture/foreign-provider.c" "$work/hosted/provider.c"
 run env MEH_BACKEND=llvm "$compiler" build "$work/hosted/main.meh" --stdlib "$stdlib" --target linux/amd64 --static-runtime --static-stdlib --runtime full --strip never --force -o "$work/hosted-control"
 run "$AMD64_HOSTED_LLVM_RUNNER" "$work/hosted-control"
 cp "$work/command.log" "$work/hosted-control-run.log"
fi
printf 'Native amd64 records: all pipelines, independent C/LLVM controls, locals, temporaries, fields, scope and rejection controls pass\n'

#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?fresh compiler required}; stdlib=${2:-$root/stdlib}
linker=${AMD64_FREESTANDING_LD:?explicit ELF linker required}
work=$(mktemp -d "${TMPDIR:-/tmp}/meh-amd64-values.XXXXXX")
cleanup() { result=$?; if [ "$result" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$work"; else printf 'Value artefacts: %s\n' "$work" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
run() { if ! "$@" > "$work/command.log" 2>&1; then cat "$work/command.log" >&2; exit 1; fi; }
fixture="$root/tests/toolchain/fixtures/amd64_value_records"
mkdir "$work/project" "$work/programme" "$work/reject" "$work/deny" "$work/foreign" "$work/nested" "$work/nested-programme" "$work/classes" "$work/class-programme" "$work/owned" "$work/owned-programme" "$work/exports" "$work/imports" "$work/imports-programme" "$work/multi" "$work/multi-programme"
cp "$fixture/main.meh" "$work/project/"
cp "$fixture/foreign.meh" "$work/foreign/main.meh"
cp "$fixture/nested.meh" "$work/nested/main.meh"
cp "$fixture/classes.meh" "$work/classes/main.meh"
cp "$fixture/owned.meh" "$work/owned/main.meh"
cp "$fixture/exports.meh" "$work/exports/main.meh"
cp "$fixture/imports.meh" "$work/imports/main.meh"
cp "$fixture/multi.meh" "$work/multi/main.meh"
cat "$fixture/multi.meh" "$fixture/multi-main-entry.meh.txt" > "$work/multi-programme/main.meh"
cp "$fixture/imports-main.meh" "$work/imports-programme/main.meh"
cp -R "$fixture/imports/." "$work/imports/"
cp -R "$fixture/imports/." "$work/imports-programme/"
mkdir "$work/reject/bad"
printf '@mod bad\nmut value:string="owned module state"\n' > "$work/reject/bad/bad.meh"
cp "$fixture/owned-main.meh" "$work/owned-programme/main.meh"
cp "$fixture/classes-main.meh" "$work/class-programme/main.meh"
cp "$fixture/nested-main.meh" "$work/nested-programme/main.meh"
cat "$fixture/main.meh" "$fixture/main-entry.meh.txt" > "$work/programme/main.meh"
cp "$fixture/provider.S" "$work/programme/"
sed 's/[.] += 32/. += 4096/' "$root/tests/toolchain/fixtures/amd64_freestanding/kernel.ld" > "$work/heap.ld"
cat > "$work/deny/blocked" <<'DENY'
#!/bin/sh
printf '%s\n' "$0" >> "$AMD64_VALUE_TOOL_LOG"
exit 97
DENY
chmod +x "$work/deny/blocked"
for tool in opt llc llvm-as llvm-link clang clang++ ld ld.lld; do ln -s blocked "$work/deny/$tool"; done
export AMD64_VALUE_TOOL_LOG="$work/tools.log" MEH_CACHE_DIR="$work/cache"
driver() {
 cat "$root/tests/toolchain/fixtures/hosted_no_coroutine.inc" "$2" > "$work/hosted-driver.c"
 if [ -n "${AMD64_RAW_RUNNER:-}" ]; then run "$AMD64_RAW_RUNNER" "$1" "$work/hosted-driver.c"
 else run "${CC:-cc}" -std=c11 -O2 -Wall -Wextra -Werror "$work/hosted-driver.c" "$1" -o "$work/check"; run "$work/check"; fi
}
for pipeline in legacy local registers; do
 for runtime in minimal full; do
 for corpus in values foreign nested classes owned exports imports multi; do
  project="$work/$corpus"; source="$fixture/$corpus.c"
  if [ "$corpus" = values ]; then project="$work/project"; source="$fixture/driver.c"; fi
  run env PATH="$work/deny:$PATH" MEH_BACKEND=amd64-native MEH_BACKEND_OBJECT_ONLY=1 MEH_AMD64_PIPELINE="$pipeline" "$compiler" build "$project/main.meh" --stdlib "$stdlib" --target linux/amd64 --runtime "$runtime" --force -o "$work/$corpus.o"
  if [ "$runtime" = full ] && [ -n "${AMD64_RAW_NM:-}" ]; then
   run "$AMD64_RAW_NM" --defined-only "$work/$corpus.o"
   if grep -E 'mehfn[.](classAlloc|retain|release|weakNil|runtimeRawAlloc|runtimeRawFree|nilDeref|divZero)$|meh[.]minimal[.]heapCursor|__meh_heap_(start|end)' "$work/command.log" > /dev/null; then
    printf 'Hosted object defines a runtime fallback\n' >&2; cat "$work/command.log" >&2; exit 1
   fi
   run "$AMD64_RAW_NM" --undefined-only "$work/$corpus.o"
   if grep -E '__meh_heap_(start|end)$' "$work/command.log" > /dev/null; then
    printf 'Hosted object requires minimal heap bounds\n' >&2; exit 1
   fi
  fi
  if [ "$corpus" = classes ] || [ "$corpus" = owned ] || [ "$corpus" = imports ] || [ "$corpus" = multi ]; then
   printf '#define VALUE_PREFIX "%s."\n' "$corpus" > "$work/$corpus-driver.c"
   if [ "$runtime" = full ]; then printf '#define RECORD_CLASS_REFERENCE 1\n#define RECORD_CLASS_HOSTED 1\n' >> "$work/$corpus-driver.c"; fi
   cat "$fixture/class-runtime.c" "$source" >> "$work/$corpus-driver.c"; source="$work/$corpus-driver.c"
  fi
  if [ "$runtime" = full ] && [ "$corpus" = exports ]; then
   printf '#define RECORD_CLASS_HOSTED 1\n#define RECORD_CLASS_OVERRIDE 1\n' > "$work/hosted-exports.c"
   cat "$source" >> "$work/hosted-exports.c"; source="$work/hosted-exports.c"
  fi
  if [ "$runtime" = full ] && { [ "$corpus" = values ] || [ "$corpus" = foreign ] || [ "$corpus" = nested ] || [ "$corpus" = exports ]; }; then
   cat "$source" "$fixture/empty-weak.c" > "$work/weak-driver.c"; source="$work/weak-driver.c"
  fi
  driver "$work/$corpus.o" "$source"

  if [ "$runtime" = minimal ] && { [ "$corpus" = classes ] || [ "$corpus" = owned ] || [ "$corpus" = imports ] || [ "$corpus" = multi ] || [ "$corpus" = exports ]; }; then
   printf '#define RECORD_CLASS_OVERRIDE 1\n' > "$work/classes-override.c"; cat "$source" >> "$work/classes-override.c"
   driver "$work/$corpus.o" "$work/classes-override.c"
  fi
 done
 done
run env PATH="$work/deny:$PATH" MEH_BACKEND=amd64-native MEH_AMD64_PIPELINE="$pipeline" CC="${AMD64_FREESTANDING_CC:-/usr/bin/clang}" "$compiler" build "$work/programme/main.meh" --stdlib "$stdlib" --target linux/amd64 --runtime minimal --linker "$linker" --linker-script "$work/heap.ld" --force -o "$work/programme-image"
if [ -n "${AMD64_EXECUTABLE_RUNNER:-}" ]; then run "$AMD64_EXECUTABLE_RUNNER" "$work/programme-image"; else run "$work/programme-image"; fi
run env PATH="$work/deny:$PATH" MEH_BACKEND=amd64-native MEH_AMD64_PIPELINE="$pipeline" "$compiler" build "$work/nested-programme/main.meh" --stdlib "$stdlib" --target linux/amd64 --runtime minimal --linker "$linker" --linker-script "$work/heap.ld" --force -o "$work/nested-image"
if [ -n "${AMD64_EXECUTABLE_RUNNER:-}" ]; then run "$AMD64_EXECUTABLE_RUNNER" "$work/nested-image"; else run "$work/nested-image"; fi
run env PATH="$work/deny:$PATH" MEH_BACKEND=amd64-native MEH_AMD64_PIPELINE="$pipeline" "$compiler" build "$work/class-programme/main.meh" --stdlib "$stdlib" --target linux/amd64 --runtime minimal --linker "$linker" --linker-script "$work/heap.ld" --force -o "$work/class-image"
if [ -n "${AMD64_EXECUTABLE_RUNNER:-}" ]; then run "$AMD64_EXECUTABLE_RUNNER" "$work/class-image"; else run "$work/class-image"; fi
run env PATH="$work/deny:$PATH" MEH_BACKEND=amd64-native MEH_AMD64_PIPELINE="$pipeline" "$compiler" build "$work/owned-programme/main.meh" --stdlib "$stdlib" --target linux/amd64 --runtime minimal --linker "$linker" --linker-script "$work/heap.ld" --force -o "$work/owned-image"
if [ -n "${AMD64_EXECUTABLE_RUNNER:-}" ]; then run "$AMD64_EXECUTABLE_RUNNER" "$work/owned-image"; else run "$work/owned-image"; fi
run env PATH="$work/deny:$PATH" MEH_BACKEND=amd64-native MEH_AMD64_PIPELINE="$pipeline" "$compiler" build "$work/imports-programme/main.meh" --stdlib "$stdlib" --target linux/amd64 --runtime minimal --linker "$linker" --linker-script "$work/heap.ld" --force -o "$work/imports-image"
if [ -n "${AMD64_EXECUTABLE_RUNNER:-}" ]; then run "$AMD64_EXECUTABLE_RUNNER" "$work/imports-image"; else run "$work/imports-image"; fi
run env PATH="$work/deny:$PATH" MEH_BACKEND=amd64-native MEH_AMD64_PIPELINE="$pipeline" "$compiler" build "$work/multi-programme/main.meh" --stdlib "$stdlib" --target linux/amd64 --runtime minimal --linker "$linker" --linker-script "$work/heap.ld" --force -o "$work/multi-image"
if [ -n "${AMD64_EXECUTABLE_RUNNER:-}" ]; then run "$AMD64_EXECUTABLE_RUNNER" "$work/multi-image"; else run "$work/multi-image"; fi
 for rejection in imported-global managed borrowed-class class-destructors class-cycle owned-borrow recursive nullable union-managed union-record-arm union-c-record union-foreign field-move free; do
  case "$rejection" in
   imported-global) body='@inc ./bad
fn Run() uint64 { ret 0 }'; message='module global requires an integer, bool, float32, float64 or a supported hosted managed handle without storage attributes';;
   managed) body='struct Outer { points:[]Point }
fn Run() uint64 { p=new Outer; ret 0 }'; message='minimal freestanding runtime supports only data-only class and struct fields';;
   borrowed-class) body='class Box { value:uint64 }
struct Outer { box:borrow[Box] }
fn Run() uint64 { p=new Outer; ret 0 }'; message='minimal managed record fields require ordinary ownership';;
   class-destructors) body='@manual
@mod manualdeath
class Box { value:uint64; fn deinit() {} }
struct Outer { box:Box }
@auto fn Run() uint64 { p=new Outer; ret 0 }'; message='native class destructors require automatic ownership, no arguments and no result';;
   class-cycle) body='class Loop { next:Loop }
fn Run() uint64 { p=new Loop; ret 0 }'; message='recursive owned class cleanup requires runtime stack growth';;
   owned-borrow) body='class Box { value:uint64 }
class Outer { box:borrow[Box] }
fn Run() uint64 { p=new Outer; ret 0 }'; message='native owned class fields require ordinary ownership';;
   recursive) body='struct Outer { next:Outer }
fn Run() uint64 { p=new Outer; ret 0 }'; message='recursively contains itself';;
   nullable) body='struct Outer { point:Point? }
fn Run() uint64 { p=new Outer; ret 0 }'; message='minimal records require nonempty plain fields without methods or nullable storage';;
   union-managed) body='union Choice { text:string; bits:uint64 }
fn Run() uint64 { value=new Choice; ret value.bits }'; message="union field 'text' cannot be a managed type";;
   union-record-arm) body='union Choice { point:Point; bits:uint64 }
fn Run() uint64 { value=new Choice; ret value.bits }'; message='native scalar unions require ordinary scalar fields';;
   union-c-record) body='union Choice { bits:uint64 }
struct Outer { choice:Choice }
fn Run(value:borrow[Outer]) uint64 { ret value.choice.bits }'; message='native C records containing unions require opaque field ownership lowering';;
   union-foreign) body='union Choice { bits:uint64 }
extern fn Other(value:borrow[Choice]) uint64
fn Run() uint64 { value=new Choice; ret Other(value) }'; message='native foreign union calls require pointer ownership lowering';;
   field-move) body='struct Outer { point:Point }
fn Run() uint64 { p=new Outer; q=move(p.point); ret q.value }'; message='move() accepts one variable argument';;
   free) body='fn Run() uint64 { p=new Point; free(p); ret 0 }'; message='cannot free a struct value';;
  esac
  printf 'struct Point { value:uint64 }\n%s\n' "$body" > "$work/reject/main.meh"
  printf 'preserve output\n' > "$work/rejected.o"; cp "$work/rejected.o" "$work/expected"
  if env MEH_BACKEND=amd64-native MEH_BACKEND_OBJECT_ONLY=1 MEH_AMD64_PIPELINE="$pipeline" "$compiler" build "$work/reject/main.meh" --stdlib "$stdlib" --target linux/amd64 --runtime minimal --force -o "$work/rejected.o" > "$work/reject.log" 2>&1; then
   printf 'Unexpectedly accepted %s\n' "$rejection" >&2; exit 1
  fi
  grep -Fq "$message" "$work/reject.log" || { cat "$work/reject.log" >&2; exit 1; }
  cmp "$work/expected" "$work/rejected.o"
 done
done
test ! -s "$work/tools.log"
if [ -n "${MEH_TEST_LLVM_COMPILER:-}" ] && [ -n "${AMD64_RAW_OPT:-}" ] && [ -n "${AMD64_RAW_LLC:-}" ]; then
 # Both native modes use the same source/value ABI and C ownership providers.
 # Keep the existing freestanding LLVM semantic control; hosted LLVM builds
 # also embed runtime bodies and are a separate provider-integration gate.
 for corpus in values foreign nested classes owned imports multi; do
  project="$work/$corpus"; source="$fixture/$corpus.c"
  if [ "$corpus" = values ]; then project="$work/project"; source="$fixture/driver.c"; fi
  run env MEH_BACKEND=llvm "$MEH_TEST_LLVM_COMPILER" emit-ir "$project/main.meh" --stdlib "$stdlib" --target linux/amd64 --freestanding --runtime minimal --force -o "$work/$corpus.ll"
printf '#define VALUE_PREFIX "mehfn."\n' > "$work/$corpus-reference.c"
  if [ "$corpus" = classes ] || [ "$corpus" = owned ] || [ "$corpus" = imports ] || [ "$corpus" = multi ]; then
   printf '#define RECORD_CLASS_REFERENCE 1\n' >> "$work/$corpus-reference.c"
   cat "$fixture/class-runtime.c" >> "$work/$corpus-reference.c"
  fi
  cat "$source" >> "$work/$corpus-reference.c"
  for optimisation in O0 O2; do
   passes=verify; if [ "$optimisation" = O2 ]; then passes='default<O2>'; fi
   run "$AMD64_RAW_OPT" "--passes=$passes" "$work/$corpus.ll" -o "$work/$corpus.bc"
   run "$AMD64_RAW_LLC" "-$optimisation" -filetype=obj -relocation-model=pic "$work/$corpus.bc" -o "$work/$corpus-reference.o"
   driver "$work/$corpus-reference.o" "$work/$corpus-reference.c"
  done
 done

fi
printf 'Native amd64 value records: minimal/hosted objects, layout, frame/heap storage, copies, private/C calls, nested/class ownership, public SysV exports, imported values, multiple results and rejection controls pass\n'

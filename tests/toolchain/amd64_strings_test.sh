#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?fresh compiler required}; stdlib=${2:-$root/stdlib}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler";; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib";; esac
work=$(mktemp -d "${TMPDIR:-/tmp}/meh-amd64-strings.XXXXXX")
cleanup() { result=$?; if [ "$result" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$work"; else printf 'String artefacts: %s\n' "$work" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
run() { if ! "$@" > "$work/command.log" 2>&1; then cat "$work/command.log" >&2; exit 1; fi; }
fixture="$root/tests/toolchain/fixtures/amd64_strings"
cat "$fixture/driver.c" "$fixture/lists.inc" "$fixture/byte_strings.inc" "$fixture/scalar_constants.inc" "$fixture/maps.inc" "$fixture/global_text.inc" "$fixture/startup.inc" "$fixture/owned_maps.inc" "$fixture/weak_fields.inc" "$fixture/literal_capacity.inc" "$fixture/callable_fields.inc" "$fixture/managed_callables.inc" "$fixture/argv.inc" "$fixture/format_abi.inc" "$fixture/defers.inc" > "$work/driver.c"
mkdir "$work/project" "$work/deny"
: > "$work/mehkfile"
cat "$fixture/main.meh" "$fixture/startup.meh" "$fixture/owned_maps.meh" "$fixture/weak_fields.meh" "$fixture/literal_capacity.meh" "$fixture/callable_fields.meh" "$fixture/managed_callables.meh" "$fixture/argv.meh" "$fixture/format_abi.meh" "$fixture/defers.meh" > "$work/main.meh"
run ruby "$fixture/native_argv.rb" "$stdlib" "$work/argv-provider.inc"
cat "$work/argv-provider.inc" >> "$work/main.meh"
cat > "$work/deny/blocked" <<'DENY'
#!/bin/sh
printf '%s\n' "$0" >> "$AMD64_STRING_TOOL_LOG"
exit 97
DENY
chmod +x "$work/deny/blocked"
for tool in opt llc llvm-as llvm-link clang clang++ ld ld.lld; do ln -s blocked "$work/deny/$tool"; done
export AMD64_STRING_TOOL_LOG="$work/tools.log" MEH_CACHE_DIR="$work/cache"
driver() {
 if [ -n "${AMD64_RAW_RUNNER:-}" ]; then run "$AMD64_RAW_RUNNER" "$1" "$2"
 else run "${CC:-cc}" -std=c11 -O2 -Wall -Wextra -Werror "$2" "$1" -o "$work/check"; run "$work/check"; fi
}
for pipeline in legacy local registers; do
 run env PATH="$work/deny:$PATH" MEH_BACKEND=amd64-native MEH_BACKEND_OBJECT_ONLY=1 MEH_AMD64_PIPELINE="$pipeline" "$compiler" build "$work/main.meh" --stdlib "$stdlib" --target linux/amd64 --runtime full --force -o "$work/strings.o"
 run ruby "$fixture/startup-metadata.rb" "$work/strings.o"
 driver "$work/strings.o" "$work/driver.c"
done
mkdir "$work/reject"
cat > "$work/reject/main.meh" <<'MEH'
class Box { text:string }
fn Fresh() Box { ret new Box }
@manual fn Run() { Fresh().text+="x" }
MEH
if env PATH="$work/deny:$PATH" MEH_BACKEND=amd64-native MEH_BACKEND_OBJECT_ONLY=1 "$compiler" build "$work/reject/main.meh" --stdlib "$stdlib" --target linux/amd64 --runtime full --force -o "$work/rejected.o" > "$work/rejection.log" 2>&1; then
 printf 'Native manual string field update was accepted\n' >&2; exit 1
fi
if ! grep -E 'native (heap classes|string field updates) require automatic ownership' "$work/rejection.log" > /dev/null || [ -e "$work/rejected.o" ]; then cat "$work/rejection.log" >&2; exit 1; fi
for family in error map; do
 for boundary in export foreign; do
  for direction in parameter result; do
   if [ "$family" = error ]; then field=failure:error; else field=values:map[string]string; fi
   printf 'struct Result { %s }\n' "$field" > "$work/reject/main.meh"
   case "$boundary:$direction" in
    export:parameter) printf 'fn Export(value:Result) {}\n';;
    export:result) printf 'fn Export() Result { ret new Result }\n';;
    foreign:parameter) printf 'extern fn CResult(value:Result)\nfn Call() { CResult(new Result) }\n';;
    foreign:result) printf 'extern fn CResult() Result\nfn Call() { _=CResult() }\n';;
   esac >> "$work/reject/main.meh"
   if env PATH="$work/deny:$PATH" MEH_BACKEND=amd64-native MEH_BACKEND_OBJECT_ONLY=1 "$compiler" build "$work/reject/main.meh" --stdlib "$stdlib" --target linux/amd64 --runtime full --force -o "$work/rejected.o" > "$work/rejection.log" 2>&1; then
    printf 'Native C %s-record %s %s was accepted\n' "$family" "$boundary" "$direction" >&2; exit 1
   fi
   if ! grep -F "native C $family-record boundaries are not yet supported" "$work/rejection.log" > /dev/null || [ -e "$work/rejected.o" ]; then cat "$work/rejection.log" >&2; exit 1; fi
  done
 done
done
[ ! -s "$work/tools.log" ] || { cat "$work/tools.log" >&2; exit 1; }
while IFS='|' read -r source diagnostic; do
 printf '%s\n' "$source" > "$work/reject/main.meh"
 if env PATH="$work/deny:$PATH" MEH_BACKEND=amd64-native MEH_BACKEND_OBJECT_ONLY=1 "$compiler" build "$work/reject/main.meh" --stdlib "$stdlib" --target linux/amd64 --runtime full --force -o "$work/rejected.o" > "$work/rejection.log" 2>&1; then
  printf 'Unsupported native list case was accepted: %s\n' "$source" >&2; exit 1
 fi
 if ! grep -F "$diagnostic" "$work/rejection.log" > /dev/null || [ -e "$work/rejected.o" ]; then cat "$work/rejection.log" >&2; exit 1; fi
done <<'CASES'
fn Unsupported() string { ret str([byte(65)],0.5,1) }|str() start must be an integer
fn Unsupported() string { ret str([byte(65)],0,1.5) }|str() count must be an integer
fn Unsupported() { for value="abc" {} }|native collection iteration currently requires supported hosted lists
fn Unsupported() { for _,value="abc" {} }|native collection iteration currently requires supported hosted lists
fn Sink() {} fn Unsupported() { for i=0; i<2; i+=1 { defer Sink() } }|native list element type is not yet supported
class Item { children:[]Item } fn Unsupported() []Item { value=new Item; ret [value] }|recursive calls require runtime stack growth
@manual fn Unsupported() int64 { ret len([int64(1)]) }|native heap classes require automatic ownership
struct Result { values:[]int64 } fn Unsupported(value:Result) Result { ret value }|native C list-record boundaries are not yet supported
mut global:[]int64 @manual fn Unsupported() { append(global,int64(1)) }|native managed global updates require automatic ownership
mut global:[]int64=[int64(1)] fn Unsupported() int64 { ret 0 }|requires a constant value
fn Unsupported() { values=new(map[string]string); values["key"]+="tail" }|native map compound stores are not yet supported
struct Value { word:int64 } fn Unsupported() { values=new(map[string]Value) }|native map values require scalars, strings, errors, classes, lists or maps
@manual fn Unsupported() int64 { values=new(map[string]string); length=len(values); free(values); ret length }|native heap classes require automatic ownership
mut text:string @manual fn Unsupported() { text="changed" }|native managed global updates require automatic ownership
class Strong { next:Strong } @unsafe fn Unsupported() { _=new Strong }|recursive calls require runtime stack growth
class Target { value:int64 } struct WeakRecord { target:weak Target } fn Unsupported() { _=new WeakRecord }|native weak record fields require weak-slot copy and cleanup support
interface WeakCallback { fn invoke(value:int64) int64 } class WeakInterface { callback:weak WeakCallback } fn Unsupported() { _=new WeakInterface }|native weak fields require hosted ordinary class targets
struct Payload { value:int64 } class ManagedCallback { callback:fn(Payload) string } fn Unsupported() { _=new ManagedCallback }|native callable arguments require scalar or reference values
struct CallableRecord { callback:fn(int64) int64 } fn Unsupported() { _=new CallableRecord }|minimal record fields require scalar values or plain records
interface View { fn read() int64 } fn Unsupported(value:borrow[View]) View,int64 { ret value,1 }|native callable result pairs require multi-lane return storage
CASES
[ ! -s "$work/tools.log" ] || { cat "$work/tools.log" >&2; exit 1; }
# Generate reference IR through production analysis and IrGen. External runtime
# providers use the same C ledger; internalise only uncalled library definitions.
cp "$root"/mehc/*.meh "$work/project/"
cp -R "$root/mehc/compiler" "$root/mehc/script" "$root/mehc/asm" "$work/project/"
cp "$fixture/reference.meh" "$work/project/main.meh"
run "$compiler" build "$work/project" --stdlib "$stdlib" --static-runtime --static-stdlib --force -o "$work/reference"
run "$work/reference" "$work/main.meh" "$stdlib" "$work/reference.ll"
opt=${LLVM_OPT:-opt}; llc=${LLVM_LLC:-llc}
roots=mehfn.ManagedMultiMixed,mehfn.ManagedMultiNumbers,mehfn.ManagedMultiCheck,mehfn.ManagedMultiOwnedCheck,mehfn.ManagedMultiClassCheck,mehfn.ManagedMultiBorrowCheck,mehfn.ManagedMulti,mehfn.ManagedMultiOwned,mehfn.ManagedMultiStack,mehfn.ManagedMultiStackControl,mehfn.ManagedMultiClass,mehfn.DeferredUnreached,mehfn.DeferredReturn,mehfn.DeferredConditional,mehfn.DeferredIterations,mehfn.DeferredNested,mehfn.DeferredFloat,mehfn.DeferredOwned,mehfn.DeferredLocals,mehfn.DeferredEachOwner,mehfn.DeferredCallee,mehfn.DeferredRecordCheck,mehfn.DeferredPairCheck,mehfn.FormatIntegerExpressions,mehfn.FormatTemplateLifetime,mehfn.FormatStringLifetime,mehfn.FormatListLifetime,mehfn.FormatMapLifetime,mehfn.FormatShadow,mehfn.FormatNoValues,mehfn.FormatStatic,mehfn.FormatScalar,mehfn.FormatCollections,mehfn.FormatDynamic,mehfn.FormatIgnored,mehfn.FormatSingle,mehfn.ArgCount,mehfn.ArgAt,mehfn.ArgValues,mehfn.ArgSnapshot,mehfn.ArgShadow,mehfn.ArgDiscard,mehfn.ArgDrop,mehfn.NativeSetArgs,mehfn.NativeStartupArgv,mehfn.ManagedFunctionAuto,mehfn.ManagedFunctionManual,mehfn.ManagedClassBorrow,mehfn.ManagedClassTake,mehfn.ManagedCallbacks,mehfn.ManagedInvoke,mehfn.ManagedBorrow,mehfn.ManagedTemporary,mehfn.ManagedStack,mehfn.CallableFresh,mehfn.CallableDrop,mehfn.CallableSet,mehfn.CallableClear,mehfn.CallableInvoke,mehfn.CallableFields,mehfn.LiteralNumbers,mehfn.WeakFreshOwner,mehfn.WeakFreshTarget,mehfn.WeakDropOwner,mehfn.WeakDropTarget,mehfn.WeakSet,mehfn.WeakView,mehfn.WeakFreshSelf,mehfn.WeakDropSelf,mehfn.WeakCase,mehfn.OwnedMapFields,mehfn.MapFieldFresh,mehfn.MapFieldDrop,mehfn.MapFieldView,mehfn.MapFieldSet,mehfn.StartupNumber,mehfn.StartupFirstRead,mehfn.StartupValues,mehfn.StartupClear,mehfn.GlobalTextValues,mehfn.GlobalTextGet,mehfn.GlobalTextSet,mehfn.GlobalErrorGet,mehfn.GlobalErrorSet,mehfn.GlobalStaticGet,mehfn.MapLoops,mehfn.MapBorrowed,mehfn.MapForeign,mehfn.MapFloat,mehfn.MapWidths,mehfn.Maps,mehfn.MapFresh,mehfn.MapEcho,mehfn.MapLookup,mehfn.GlobalLists,mehfn.GlobalListSet,mehfn.GlobalListGet,mehfn.GlobalListClear,mehfn.ConstantBoolean,mehfn.RuneValue,mehfn.ConstantUnsigned,mehfn.ConstantSigned,mehfn.ConstantFloat,mehfn.NewBytes,mehfn.StringBytes,mehfn.BytesString,mehfn.BytesRangeString,mehfn.ScalarSlice,mehfn.ByteSlice,mehfn.ManagedLists,mehfn.StringLists,mehfn.StringListAt,mehfn.ErrorListAt,mehfn.StringListEcho,mehfn.StringListPair,mehfn.ByteLists,mehfn.ByteNew,mehfn.ByteLiteral,mehfn.ByteEcho,mehfn.ByteAt,mehfn.ByteSet,mehfn.ByteAppend,mehfn.BytePair,mehfn.ScalarListFloatAt,mehfn.ScalarLists,mehfn.ScalarListDefault,mehfn.ScalarListEcho,mehfn.ScalarListAt,mehfn.ScalarListPair,mehfn.BorrowedReceivers,mehfn.NilBorrowedMethod,mehfn.FallibleConstructors,mehfn.Errors,mehfn.ErrorDefault,mehfn.ErrorEcho,mehfn.ErrorPair,mehfn.ErrorText,mehfn.Destructors,mehfn.Constructors,mehfn.Methods,mehfn.NilMethod,mehfn.Run,mehfn.Literal,mehfn.Echo,mehfn.Borrow,mehfn.Join,mehfn.Length,mehfn.Byte,mehfn.Foreign,mehfn.Forward,mehfn.Constant,mehfn.Default,mehfn.Project,mehfn.Snapshot,mehfn.Pair,mehfn.Move,mehfn.Range,mehfn.From,mehfn.Until,mehfn.All,mehfn.SliceTemporary,mehfn.SliceSnapshot,mehfn.Mutation,mehfn.Chain,mehfn.Prepend,mehfn.ChainSnapshot,mehfn.PrefixSnapshot,mehfn.PrependCase,mehfn.FieldUpdates,mehfn.SignedText,mehfn.UnsignedText,mehfn.NarrowText,mehfn.ByteText,mehfn.FloatText,mehfn.RoundedText,mehfn.BoolText,mehfn.IdentityText,mehfn.ConversionLifetime
run "$opt" --passes=internalize,globaldce,verify --internalize-public-api-list="$roots" "$work/reference.ll" -o "$work/reference.bc"
printf '#define LLVM_PRIVATE_ABI 1\n' > "$work/reference-driver.c"
sed 's/strings[.]/mehfn./g' "$work/driver.c" >> "$work/reference-driver.c"
for level in 0 2; do
 passes=verify; if [ "$level" = 2 ]; then passes='default<O2>,verify'; fi
 run "$opt" "--passes=$passes" "$work/reference.bc" -o "$work/optimised.bc"
 run "$llc" -O"$level" -filetype=obj -relocation-model=pic "$work/optimised.bc" -o "$work/reference.o"
 driver "$work/reference.o" "$work/reference-driver.c"
done
# Check module globals, constants and functions with the builtin's name.
mkdir "$work/shadow"
cat > "$work/shadow-driver.c" <<'C'
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
extern void ShadowClear(void) __asm__("argvshadow.ShadowClear");
extern int64_t Shadow(void) __asm__("argvshadow.Shadow");
void shadow_retain(uintptr_t value) __asm__("mehfn.listRetain");
void shadow_release(uintptr_t value,uintptr_t callback) __asm__("mehfn.listRelease");
void shadow_string(uintptr_t value) __asm__("mehfn.strRelease");
struct shadow_list { int32_t refs; int64_t length,capacity; uintptr_t *items; };
static unsigned shadow_live;
uintptr_t shadow_new(int64_t count,uintptr_t items) __asm__("mehfn.listNew");
void shadow_grow(uintptr_t address,int64_t length) __asm__("mehfn.listGrow");
uintptr_t shadow_new(int64_t count,uintptr_t items) {
 struct shadow_list *p=calloc(1,sizeof *p); if(!p) abort();
 p->refs=1; p->length=p->capacity=count; p->items=(void *)items; ++shadow_live; return (uintptr_t)p;
}
void shadow_grow(uintptr_t address,int64_t length) {
 struct shadow_list *p=(void *)address; int64_t capacity=p->capacity ? p->capacity*2 : 4;
 while(capacity<=length) capacity*=2;
 p->items=realloc(p->items,(size_t)capacity*8); if(!p->items) abort(); p->capacity=capacity;
}
void shadow_retain(uintptr_t value) {
 if(value && *(int32_t *)value!=INT32_MAX) { if(*(int32_t *)value<=0) abort(); ++*(int32_t *)value; }
}
void shadow_release(uintptr_t value,uintptr_t callback) {
 if(!value || *(int32_t *)value==INT32_MAX) return;
 struct shadow_list *p=(void *)value; if(p->refs<=0) abort();
 if(--p->refs==0) {
  for(int64_t i=0;callback && i<p->length;++i) ((void (*)(uintptr_t))callback)(p->items[i]);
  free(p->items); free(p); if(!shadow_live) abort(); --shadow_live;
 }
}
void shadow_string(uintptr_t value) { if(value && *(int32_t *)value!=INT32_MAX) abort(); }
int main(void) { if(Shadow()!=EXPECTED) abort(); ShadowClear(); if(shadow_live) abort(); return 0; }
C
while IFS='|' read -r expected source; do
 printf '@mod argvshadow\n%s\n' "$source" > "$work/shadow/main.meh"
 printf '#define EXPECTED %s\n' "$expected" > "$work/shadow.c"
 cat "$work/shadow-driver.c" >> "$work/shadow.c"
 for pipeline in legacy local registers; do
  run env PATH="$work/deny:$PATH" MEH_BACKEND=amd64-native MEH_BACKEND_OBJECT_ONLY=1 MEH_AMD64_PIPELINE="$pipeline" "$compiler" build "$work/shadow/main.meh" --stdlib "$stdlib" --target linux/amd64 --runtime full --force -o "$work/argvshadow.o"
  driver "$work/argvshadow.o" "$work/shadow.c"
 done
 run "$work/reference" "$work/shadow/main.meh" "$stdlib" "$work/shadow.ll" argvshadow
 run "$opt" --passes=internalize,globaldce,verify --internalize-public-api-list=argvshadow.Shadow,argvshadow.ShadowClear "$work/shadow.ll" -o "$work/shadow.bc"
 cp "$work/shadow.c" "$work/shadow-reference.c"
 for level in 0 2; do
  passes=verify; if [ "$level" = 2 ]; then passes='default<O2>,verify'; fi
  run "$opt" "--passes=$passes" "$work/shadow.bc" -o "$work/shadow-optimised.bc"
  run "$llc" -O"$level" -filetype=obj -relocation-model=pic "$work/shadow-optimised.bc" -o "$work/shadow-reference.o"
  driver "$work/shadow-reference.o" "$work/shadow-reference.c"
 done
done <<'CASES'
1|mut argv:[]string=["global"] fn Shadow() int64 { ret len(argv) } fn ShadowClear() { argv=nil }
73|const argv:int64=73 fn Shadow() int64 { ret argv } fn ShadowClear() {}
41|fn argv() int64 { ret 41 } fn Shadow() int64 { ret argv() } fn ShadowClear() {}
CASES
[ ! -s "$work/tools.log" ] || { cat "$work/tools.log" >&2; exit 1; }
printf 'Native amd64 strings: ownership, fields, operations, C buffers and tuples pass with LLVM O0/O2 controls\n'

#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?fresh compiler required}; stdlib=${2:-$root/stdlib}
linker=${AMD64_FREESTANDING_LD:?explicit ELF linker required}
clang=${AMD64_FREESTANDING_CC:-/usr/bin/clang}
mkdir -p /tmp/meh-build
work=$(mktemp -d /tmp/meh-build/amd64-callbacks.XXXXXX)
cleanup() { result=$?; if [ "$result" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$work"; else printf 'Callback artefacts: %s\n' "$work" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
run() { if ! "$@" > "$work/command.log" 2>&1; then cat "$work/command.log" >&2; exit 1; fi; }
fixture="$root/tests/toolchain/fixtures/amd64_indirect_calls"
mkdir -p "$work/project" "$work/deny"
: > "$work/mehkfile"
cat "$root/tests/toolchain/fixtures/hosted_no_coroutine.inc" "$fixture/driver.c" > "$work/driver.c"
cat "$root/tests/toolchain/fixtures/hosted_no_coroutine.inc" "$fixture/typed-driver.c" > "$work/typed-driver.c"
cat "$root/tests/toolchain/fixtures/hosted_no_coroutine.inc" "$fixture/owned-driver.c" > "$work/typed-owned-driver.c"
cp "$fixture/main.meh" "$fixture/callback.S" "$work/project/"
cp "$root/tests/toolchain/fixtures/amd64_freestanding/start.S" "$root/tests/toolchain/fixtures/amd64_freestanding/kernel.ld" "$work/project/"
cat > "$work/linker" <<'LINK'
#!/bin/sh
for argument; do case "$argument" in */mehc-native.o) cp "$argument" "$AMD64_CALLBACK_OBJECT";; esac; done
exec "$AMD64_CALLBACK_LINKER" "$@"
LINK
cat > "$work/deny/blocked" <<'DENY'
#!/bin/sh
printf '%s\n' "$0" >> "$AMD64_CALLBACK_TOOL_LOG"
exit 97
DENY
chmod +x "$work/linker" "$work/deny/blocked"
for tool in opt llc llvm-as llvm-link; do ln -s blocked "$work/deny/$tool"; done
export AMD64_CALLBACK_LINKER="$linker" AMD64_CALLBACK_TOOL_LOG="$work/tools.log" MEH_CACHE_DIR="$work/cache"
run "$clang" --target=x86_64-unknown-none-elf -c "$fixture/callback.S" -o "$work/provider.o"
build() { env PATH="$work/deny:$PATH" MEH_BACKEND=amd64-native CC="$clang" "$compiler" build "$work/project/main.meh" --stdlib "$stdlib" --target none/amd64 --freestanding --runtime "$1" --linker "$work/linker" --linker-script "$work/project/kernel.ld" --strip never --force -o "$work/kernel"; }
driver() {
 run "$linker" -r "$1" "$work/provider.o" -o "$work/combined.o"
 if [ -n "${AMD64_RAW_RUNNER:-}" ]; then run "$AMD64_RAW_RUNNER" "$work/combined.o" "$work/driver.c"
 else run "${CC:-cc}" -std=c11 -O2 -Wall -Wextra -Werror "$work/driver.c" "$work/combined.o" -o "$work/driver"; run "$work/driver"; fi
}
for pipeline in legacy local registers; do
 export MEH_AMD64_PIPELINE="$pipeline"
 for mode in basic minimal; do
  export AMD64_CALLBACK_OBJECT="$work/$pipeline-$mode.o"
  run build "$mode"
  if [ -n "${AMD64_EXECUTABLE_RUNNER:-}" ]; then run "$AMD64_EXECUTABLE_RUNNER" "$work/kernel.elf"; else run "$work/kernel.elf"; fi
  driver "$AMD64_CALLBACK_OBJECT"
 done
done
# Use the same callback corpus and direct C controls in ordinary Linux minimal
# startup and library objects. Function aliases must retain address-only bodies.
mkdir "$work/process" "$work/library"
sed '/^@asm.*start[.]S/d; s/@asm none\/amd64/@asm linux\/amd64/' "$fixture/main.meh" > "$work/process/main.meh"
cat >> "$work/process/main.meh" <<'MEH'
@asm linux/amd64 "ownership.S"
class Box { value:int64 }
extern fn Frees() int64
@unsafe fn OwnerStore(address:uint64) { rawStore64(address,8,rawLoad64(address,8)+1) }
@unsafe fn release(address:uint64) { OwnerStore(address) }
@unsafe fn ownedCallback() int64
{
 p=new Box; p.value=41
 callback=rawSymbolAddress("mehfn.main.release")
 if callback!=rawSymbolAddress("mehfn.main.release") { ret -1 }
 _ = rawSymbolAddress("mehfn.main.release")
 rawCallFn(callback,rawAddr(p))
 ret p.value
}
fn main() int64
{
 if KernelMain()!=0 { ret 91 }
 if ownedCallback()!=42 or Frees()!=1 { ret 92 }
 ret 0
}
MEH
cp "$root/tests/toolchain/fixtures/amd64_minimal_startup/provider.S" "$work/process/ownership.S"
cp "$fixture/callback.S" "$work/process/"
sed '/^@asm/d; s/mehfn[.]MehCallback/callbacks.MehCallback/g' "$fixture/main.meh" > "$work/library/main.meh"
sed 's/"mehfn[.]" #name/"callbacks." #name/' "$work/driver.c" > "$work/process-driver.c"
mkdir "$work/qualified"
printf '@mod hooks\n' > "$work/qualified/main.meh"
sed 's/"mehfn[.]main[.]release"/"mehfn.hooks.release"/g; s/"mehfn[.]MehCallback"/"mehfn.hooks.MehCallback"/g' "$work/process/main.meh" >> "$work/qualified/main.meh"
cp "$work/process/callback.S" "$work/process/ownership.S" "$work/qualified/"
for pipeline in legacy local registers; do
 export MEH_AMD64_PIPELINE="$pipeline"
 run env PATH="$work/deny:$PATH" MEH_BACKEND=amd64-native CC="$clang" "$compiler" build "$work/process/main.meh" --stdlib "$stdlib" --target linux/amd64 --runtime minimal --linker "$linker" --linker-script "$work/project/kernel.ld" --force -o "$work/programme"
 if [ -n "${AMD64_EXECUTABLE_RUNNER:-}" ]; then run "$AMD64_EXECUTABLE_RUNNER" "$work/programme"; else run "$work/programme"; fi
 run env PATH="$work/deny:$PATH" MEH_BACKEND=amd64-native CC="$clang" "$compiler" build "$work/qualified/main.meh" --stdlib "$stdlib" --target linux/amd64 --runtime minimal --linker "$linker" --linker-script "$work/project/kernel.ld" --force -o "$work/qualified-programme"
 if [ -n "${AMD64_EXECUTABLE_RUNNER:-}" ]; then run "$AMD64_EXECUTABLE_RUNNER" "$work/qualified-programme"; else run "$work/qualified-programme"; fi
 for runtime in minimal full; do
 run env PATH="$work/deny:$PATH" MEH_BACKEND=amd64-native MEH_BACKEND_OBJECT_ONLY=1 "$compiler" build "$work/library/main.meh" --stdlib "$stdlib" --target linux/amd64 --runtime "$runtime" --force -o "$work/callbacks.o"
 run "$linker" -r "$work/callbacks.o" "$work/provider.o" -o "$work/combined.o"
 if [ -n "${AMD64_RAW_RUNNER:-}" ]; then run "$AMD64_RAW_RUNNER" "$work/combined.o" "$work/process-driver.c"
 else run "${CC:-cc}" -std=c11 -O2 -Wall -Wextra -Werror "$work/process-driver.c" "$work/combined.o" -o "$work/driver"; run "$work/driver"; fi
 done
 # A misspelled external symbol must fail linking without replacing output.
 cp "$work/process/main.meh" "$work/process/accepted"
 sed 's/ClobberCallback/MissingCallback/' "$work/process/accepted" > "$work/process/main.meh"
 cp "$work/programme" "$work/expected-programme"
 if env MEH_BACKEND=amd64-native CC="$clang" "$compiler" build "$work/process/main.meh" --stdlib "$stdlib" --target linux/amd64 --runtime minimal --linker "$linker" --linker-script "$work/project/kernel.ld" --force -o "$work/programme" > "$work/process-reject.log" 2>&1; then
  printf 'Unexpectedly linked missing callback\n' >&2; exit 1
 fi
 grep -Fq MissingCallback "$work/process-reject.log" || { cat "$work/process-reject.log" >&2; exit 1; }
 cmp "$work/expected-programme" "$work/programme"
 mv "$work/process/accepted" "$work/process/main.meh"
done
test ! -s "$work/tools.log"
reject() {
 expected=$1; mode=$2
 cp "$work/kernel.elf" "$work/expected.elf"
 if build "$mode" > "$work/reject.log" 2>&1; then cat "$work/reject.log" >&2; exit 1; fi
 grep -Eq "$expected" "$work/reject.log" || { cat "$work/reject.log" >&2; exit 1; }
 cmp "$work/expected.elf" "$work/kernel.elf"
}
reject 'raw callbacks require freestanding basic or minimal mode' none
for entry in \
 'unsafe function|fn Bad(callback:uint64,address:uint64) { rawCallFn(callback,address) }' \
 'accepts a function address|@unsafe fn Bad(callback:uint64) { rawCallFn(callback) }' \
 'requires a uint64 argument|@unsafe fn Bad(callback:uint64) { rawCallFn(callback,1.5) }' \
 'return value 1 must be int64, got invalid type|@unsafe fn Bad(callback:uint64,address:uint64) int64 { ret rawCallFn(callback,address) }'; do
 expected=${entry%%|*}; body=${entry#*|}
 printf '%s\n' "$body" > "$work/project/main.meh"
 reject "$expected" basic
done
cp "$fixture/main.meh" "$work/project/main.meh"
if [ -n "${MEH_TEST_LLVM_COMPILER:-}" ] && [ -n "${AMD64_RAW_OPT:-}" ] && [ -n "${AMD64_RAW_LLC:-}" ]; then
 for mode in basic minimal; do
  run env MEH_BACKEND=llvm "$MEH_TEST_LLVM_COMPILER" emit-ir "$work/project/main.meh" --stdlib "$stdlib" --freestanding --runtime "$mode" --target linux/amd64 --force -o "$work/reference.ll"
  for optimisation in O0 O2; do
   passes=verify; if [ "$optimisation" = O2 ]; then passes='default<O2>'; fi
   run "$AMD64_RAW_OPT" "--passes=$passes" "$work/reference.ll" -o "$work/reference.bc"
   run "$AMD64_RAW_LLC" "-$optimisation" -filetype=obj -relocation-model=pic "$work/reference.bc" -o "$work/reference.o"
   driver "$work/reference.o"
  done
 done
fi
if [ -n "${MEH_TEST_LLVM_COMPILER:-}" ] && [ -n "${AMD64_RAW_OPT:-}" ] && [ -n "${AMD64_RAW_LLC:-}" ]; then
 # Independent C ownership providers validate the mixed callback/class source.
 sed '/^extern int64_t programme/,$d' "$root/tests/toolchain/fixtures/amd64_minimal_startup/driver.c" > "$work/owned-driver.c"
 cat >> "$work/owned-driver.c" <<'C'
extern int64_t programme(void) __asm__("mehfn.RunOwned");
int main(void) { return programme()!=0 || Frees()!=1; }
C
 mkdir "$work/owned-reference"
 sed '/^@asm/d; s/^fn main()/fn RunOwned()/' "$work/process/main.meh" > "$work/owned-reference/main.meh"
 run env MEH_BACKEND=llvm "$MEH_TEST_LLVM_COMPILER" emit-ir "$work/owned-reference/main.meh" --stdlib "$stdlib" --freestanding --runtime minimal --target linux/amd64 --force -o "$work/owned.ll"
 for optimisation in O0 O2; do
  passes=verify; if [ "$optimisation" = O2 ]; then passes='default<O2>'; fi
  run "$AMD64_RAW_OPT" "--passes=$passes" "$work/owned.ll" -o "$work/owned.bc"
  run "$AMD64_RAW_LLC" "-$optimisation" -filetype=obj -relocation-model=pic "$work/owned.bc" -o "$work/owned.o"
  run "$linker" -r "$work/owned.o" "$work/provider.o" -o "$work/combined.o"
  if [ -n "${AMD64_RAW_RUNNER:-}" ]; then run "$AMD64_RAW_RUNNER" "$work/combined.o" "$work/owned-driver.c"
  else run "${CC:-cc}" -std=c11 -O2 -Wall -Wextra -Werror "$work/owned-driver.c" "$work/combined.o" -o "$work/driver"; run "$work/driver"; fi
 done
fi
# Hosted typed callbacks use the public data/itab pair. The C invoke routines
# consume the dispatch hold, poison all volatile registers and check exact
# reference counts, including replacement of the original owner by an argument.
mkdir "$work/typed" "$work/owned-callables"
cp "$fixture/owned.meh" "$work/owned-callables/main.meh"
cp "$fixture/typed.meh" "$work/typed/main.meh"
typed_driver() {
 if [ -n "${AMD64_RAW_RUNNER:-}" ]; then run "$AMD64_RAW_RUNNER" "$1" "$work/typed-driver.c"
 else run "${CC:-cc}" -std=c11 -O2 -Wall -Wextra -Werror "$work/typed-driver.c" "$1" -o "$work/typed-driver"; run "$work/typed-driver"; fi
}
owned_driver() {
 if [ -n "${AMD64_RAW_RUNNER:-}" ]; then run "$AMD64_RAW_RUNNER" "$1" "$work/typed-owned-driver.c"
 else run "${CC:-cc}" -std=c11 -O2 -Wall -Wextra -Werror "$work/typed-owned-driver.c" "$1" -o "$work/owned-driver"; run "$work/owned-driver"; fi
}
for pipeline in legacy local registers; do
 run env PATH="$work/deny:$PATH" MEH_BACKEND=amd64-native MEH_BACKEND_OBJECT_ONLY=1 MEH_AMD64_PIPELINE="$pipeline" "$compiler" build "$work/typed/main.meh" --stdlib "$stdlib" --target linux/amd64 --runtime full --force -o "$work/callbacks.o"
 typed_driver "$work/callbacks.o"
 run env PATH="$work/deny:$PATH" MEH_BACKEND=amd64-native MEH_BACKEND_OBJECT_ONLY=1 MEH_AMD64_PIPELINE="$pipeline" "$compiler" build "$work/owned-callables/main.meh" --stdlib "$stdlib" --target linux/amd64 --runtime full --force -o "$work/callbacks.o"
 owned_driver "$work/callbacks.o"
done

while IFS='|' read -r source diagnostic callable_abi; do
 printf '%s\n' "$source" > "$work/typed/main.meh"
 rc=0
 env PATH="$work/deny:$PATH" MEH_BACKEND=amd64-native MEH_BACKEND_OBJECT_ONLY=1 MEH_AMD64_CALLABLE_ABI="${callable_abi:-${MEH_AMD64_CALLABLE_ABI:-closed}}" "$compiler" build "$work/typed/main.meh" --stdlib "$stdlib" --target linux/amd64 --runtime full --force -o "$work/rejected.o" > "$work/typed-rejection.log" 2>&1 || rc=$?
 if [ "$rc" -ne 1 ] || ! grep -Fq "$diagnostic" "$work/typed-rejection.log" || [ -e "$work/rejected.o" ]; then cat "$work/typed-rejection.log" >&2; exit 1; fi
done <<'TYPED_REJECTIONS'
struct Record { value:int64 } fn Unsupported(callback:borrow[fn(Record) int64]) int64 { ret callback(new Record) }|native callable arguments require scalar or reference values
fn Unsupported(callback:borrow[fn(value:borrow[string]) borrow(value) string],value:borrow[string]) int64 { ret len(callback(value)) }|native callable results require scalar or owned reference values
fn Unsupported(callback:borrow[fn(int64) any,int64]) { a,b=callback(1) }|native callable result pairs require multi-lane return storage
struct Record { value:int64 } fn Unsupported(callback:borrow[fn(int64) int64],value:Record) int64 { ret callback(value.value) }|native callable values require scalar or reference host signatures
fn Unsupported(callback:fn(int64) int64,value:int64) int64 { if value>0 { ret Unsupported(callback,value-1) }; ret callback(value) }|open callable frame boundary|closed
extern fn Foreign(callback:borrow[fn(int64) int64]) int64 fn Unsupported(callback:borrow[fn(int64) int64]) int64 { ret Foreign(callback) }|native C callable arguments require pair ownership lowering
extern fn Foreign() fn(int64) int64 fn Unsupported() fn(int64) int64 { ret Foreign() }|native C callable results require pair ownership lowering
@manual fn Unsupported(callback:borrow[fn(int64) int64]) int64 { ret len([int64(1)])+callback(1) }|native heap classes require automatic ownership
class State { value:int64 } mut global:State=nil @manual fn Unsupported() bool { ret global==nil }|native managed global reads require automatic ownership
class State { value:int64 } mut global:State=nil @manual fn Unsupported() { global=nil }|native managed global updates require automatic ownership
struct Record { value:int64 } mut callback:fn(Record) int64 fn Unsupported() int64 { ret 0 }|native callable arguments require scalar or reference values
mut callback:fn(int64) int64 @manual fn Unsupported() { callback=nil }|native managed global updates require automatic ownership
TYPED_REJECTIONS
[ ! -s "$work/tools.log" ] || { cat "$work/tools.log" >&2; exit 1; }
controls='C only (LLVM tools not configured)'
if [ -n "${MEH_TEST_LLVM_COMPILER:-}" ] && [ -n "${AMD64_RAW_OPT:-}" ] && [ -n "${AMD64_RAW_LLC:-}" ]; then
 mkdir "$work/typed-reference-project"
 cp "$root"/mehc/*.meh "$work/typed-reference-project/"
 cp -R "$root/mehc/compiler" "$root/mehc/script" "$root/mehc/asm" "$work/typed-reference-project/"
 cp "$root/tests/toolchain/fixtures/amd64_strings/reference.meh" "$work/typed-reference-project/main.meh"
 run "$compiler" build "$work/typed-reference-project" --stdlib "$stdlib" --static-runtime --static-stdlib --force -o "$work/typed-reference"
 # Use production C exports: whole-object private Meh signatures deliberately
 # retain LLVM's aggregate ABI and cannot serve as direct C boundary controls.
 run "$work/typed-reference" "$fixture/typed.meh" "$stdlib" "$work/typed.ll" callbacks
 roots=callbacks.Invoke,callbacks.Grouped,callbacks.Forward,callbacks.Twice,callbacks.Boundary,callbacks.Narrow,callbacks.Boolean,callbacks.Widened,callbacks.ByteArgument,callbacks.UnsignedArgument,callbacks.ByteResult,callbacks.UnsignedResult,callbacks.Floating,callbacks.FloatWidth,callbacks.Nothing,callbacks.Ordered,callbacks.Stacked
 run "$AMD64_RAW_OPT" --passes=internalize,globaldce,verify --internalize-public-api-list="$roots" "$work/typed.ll" -o "$work/typed.bc"
 for level in 0 2; do
  passes=verify; if [ "$level" = 2 ]; then passes='default<O2>,verify'; fi
  run "$AMD64_RAW_OPT" "--passes=$passes" "$work/typed.bc" -o "$work/typed-optimised.bc"
  run "$AMD64_RAW_LLC" -O"$level" -filetype=obj -relocation-model=pic "$work/typed-optimised.bc" -o "$work/typed.o"
  typed_driver "$work/typed.o"
 done
 run "$work/typed-reference" "$fixture/owned.meh" "$stdlib" "$work/owned-callables.ll" callbacks
 roots=callbacks.GlobalCallbackGet,callbacks.GlobalCallbackSet,callbacks.GlobalCallbackClear,callbacks.GlobalCallbackRead,callbacks.GlobalCallableLifetime,callbacks.GlobalCallableAlias,callbacks.GlobalCallableShare,callbacks.GlobalCallableReturn,callbacks.GlobalCallableShadow,callbacks.GlobalCallableCapture,callbacks.GlobalCallableReplacement,callbacks.Local,callbacks.Alias,callbacks.Replace,callbacks.Move,callbacks.Share,callbacks.OwnedArgument,callbacks.BorrowedTemporary,callbacks.BorrowedLocal,callbacks.OwnedLocal,callbacks.Returned,callbacks.Taken,callbacks.BorrowedResult,callbacks.BorrowedReassign,callbacks.Nil,callbacks.Branch,callbacks.Loop,callbacks.Equality,callbacks.Discard,callbacks.Maker,callbacks.Empty,callbacks.Pass,callbacks.Stacked,callbacks.ClosureLocal,callbacks.ClosureMutate,callbacks.ClosureReturned,callbacks.ClosureShadow,callbacks.ClosureNested,callbacks.ClosureLoop,callbacks.ClosureEmpty,callbacks.ClosureFloating,callbacks.ClosureOwner,callbacks.GlobalLifetime,callbacks.GlobalAlias,callbacks.GlobalShadow,callbacks.GlobalReentry,callbacks.GlobalRead,callbacks.GlobalSet,callbacks.GlobalClear
 roots=$roots,callbacks.CaptureMaker,callbacks.MakeCallableCapture,callbacks.ClosureCallableCapture,callbacks.ClosureCallableReturned,callbacks.ClosureCallableOwner,callbacks.ClosureInterfaceCapture
 run "$AMD64_RAW_OPT" --passes=internalize,globaldce,verify --internalize-public-api-list="$roots" "$work/owned-callables.ll" -o "$work/owned-callables.bc"
 for level in 0 2; do
  passes=verify; if [ "$level" = 2 ]; then passes='default<O2>,verify'; fi
  run "$AMD64_RAW_OPT" "--passes=$passes" "$work/owned-callables.bc" -o "$work/owned-callables-optimised.bc"
  run "$AMD64_RAW_LLC" -O"$level" -filetype=obj -relocation-model=pic "$work/owned-callables-optimised.bc" -o "$work/owned-callables.o"
  owned_driver "$work/owned-callables.o"
 done
 controls='C and LLVM O0/O2'
fi
printf 'Native amd64 callbacks: raw, borrowed and owned typed calls, all pipelines, %s controls and exact lifetimes pass\n' "$controls"

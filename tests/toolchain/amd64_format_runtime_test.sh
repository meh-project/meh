#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: amd64_format_runtime_test.sh COMPILER [STDLIB]}
stdlib=${2:-$root/stdlib}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
work=$(mktemp -d "${TMPDIR:-/tmp}/meh-amd64-format.XXXXXX")
cleanup() {
 rc=$?
 if [ "$rc" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$work";
 else printf 'Format artefacts: %s\n' "$work" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
run() { if ! "$@" > "$work/command.log" 2>&1; then cat "$work/command.log" >&2; exit 1; fi; }
fixture="$root/tests/toolchain/fixtures/amd64_format"
mkdir "$work/probe" "$work/host" "$work/deny" "$work/declarations"
: > "$work/mehkfile"
cp "$fixture/main.meh" "$work/probe/main.meh"
cp "$fixture/host.meh" "$work/host/main.meh"
cp "$fixture/runtime_declarations.meh" "$work/declarations/main.meh"
cp -R "$fixture/anyasserttypes" "$work/probe/"
cp -R "$fixture/anyasserttypes" "$work/host/"
cat "$fixture/process_exit.meh" >> "$work/probe/main.meh"
cat "$fixture/process_exit.meh" >> "$work/host/main.meh"
cat "$fixture/build_metadata.meh" >> "$work/probe/main.meh"
cat "$fixture/build_metadata.meh" >> "$work/host/main.meh"
# emit-ir does not execute build blocks; exercise evaluated values through the
# normal native build, with the C caller checking their exact results.
cat "$fixture/build_values.meh" >> "$work/probe/main.meh"
cat "$fixture/tuple_globals.meh" >> "$work/probe/main.meh"
cat "$fixture/tuple_globals.meh" >> "$work/host/main.meh"
cat "$fixture/named_interfaces.meh" >> "$work/probe/main.meh"
cat "$fixture/named_interfaces.meh" >> "$work/host/main.meh"
cat "$fixture/managed_maps.meh" >> "$work/probe/main.meh"
cat "$fixture/managed_maps.meh" >> "$work/host/main.meh"
cat "$fixture/result_matches.meh" >> "$work/probe/main.meh"
cat "$fixture/result_match_each_native.meh" >> "$work/probe/main.meh"
cat "$fixture/result_matches.meh" >> "$work/host/main.meh"
cat "$fixture/runtime_intrinsics.meh" >> "$work/probe/main.meh"
cat "$fixture/runtime_intrinsics.meh" >> "$work/host/main.meh"
cat "$fixture/runtime_environment.meh" >> "$work/probe/main.meh"
cat "$fixture/runtime_environment.meh" >> "$work/host/main.meh"
cat "$fixture/scalar_matches.meh" >> "$work/probe/main.meh"
cat "$fixture/scalar_matches.meh" >> "$work/host/main.meh"
cat "$fixture/scalar_unions.meh" >> "$work/probe/main.meh"
cat "$fixture/scalar_unions.meh" >> "$work/host/main.meh"
cat "$fixture/callable_results.meh" >> "$work/probe/main.meh"
cat "$fixture/callable_results.meh" >> "$work/host/main.meh"
cat "$fixture/float_globals.meh" >> "$work/probe/main.meh"
cat "$fixture/float_globals.meh" >> "$work/host/main.meh"
cat "$fixture/string_matches.meh" >> "$work/probe/main.meh"
cat "$fixture/string_matches.meh" >> "$work/host/main.meh"
cat "$fixture/buffers.meh" >> "$work/probe/main.meh"
cat "$fixture/buffers.meh" >> "$work/host/main.meh"
cat "$fixture/any_values.meh" >> "$work/probe/main.meh"
cat "$fixture/pair_lists.meh" >> "$work/probe/main.meh"
cat "$fixture/raw_values.meh" >> "$work/probe/main.meh"
cat "$fixture/runtime_handles.meh" >> "$work/probe/main.meh"
cat "$fixture/owned_sets.meh" >> "$work/probe/main.meh"
cat "$fixture/any_values.meh" >> "$work/host/main.meh"
cat "$fixture/pair_lists.meh" >> "$work/host/main.meh"
cat "$fixture/raw_values.meh" >> "$work/host/main.meh"
cat "$fixture/runtime_handles.meh" >> "$work/host/main.meh"
cat "$fixture/owned_sets.meh" >> "$work/host/main.meh"
cat "$fixture/map_any.meh" >> "$work/probe/main.meh"
cat "$fixture/map_any.meh" >> "$work/host/main.meh"
cat "$fixture/runtime_embedded.meh" >> "$work/probe/main.meh"
cat "$fixture/runtime_embedded.meh" >> "$work/host/main.meh"
cat "$fixture/runtime_descriptors.meh" >> "$work/probe/main.meh"
cat "$fixture/runtime_descriptors.meh" >> "$work/host/main.meh"
cat "$fixture/runtime_profile.meh" >> "$work/probe/main.meh"
cat "$fixture/runtime_profile.meh" >> "$work/host/main.meh"
cat "$fixture/driver.c" "$fixture/named_interfaces.inc" "$fixture/managed_maps.inc" "$fixture/runtime_intrinsics.inc" "$fixture/runtime_environment.inc" "$fixture/scalar_matches.inc" "$fixture/string_matches.inc" "$fixture/buffers.inc" "$fixture/any_values.inc" "$fixture/pair_lists.inc" "$fixture/raw_values.inc" "$fixture/runtime_handles.inc" "$fixture/owned_sets.inc" "$fixture/scalar_unions.inc" "$fixture/callable_results.inc" "$fixture/float_globals.inc" "$fixture/map_any.inc" "$fixture/runtime_embedded.inc" "$fixture/runtime_descriptors.inc" "$fixture/runtime_profile.inc" > "$work/driver.c"
cat > "$work/deny/blocked" <<'BLOCK'
#!/bin/sh
printf '%s\n' "$0" >> "$MEH_DENIED_TOOL_LOG"
exit 97
BLOCK
chmod +x "$work/deny/blocked"
for tool in opt llc llvm-as llvm-link clang clang++ ld ld.lld; do ln -s blocked "$work/deny/$tool"; done
export MEH_CACHE_DIR="$work/cache" MEH_DENIED_TOOL_LOG="$work/denied.log"
# Override explicit tool paths as well as PATH during native emission.
native() { env PATH="$work/deny:$PATH" LLVM_OPT="$work/deny/opt" LLVM_LLC="$work/deny/llc" LLVM_AS="$work/deny/llvm-as" LLVM_LINK="$work/deny/llvm-link" MEH_BACKEND=amd64-native "$@"; }
# A fresh LLVM runtime is an execution oracle, separate from the native
# programme emission below. Export its actual definitions for archive-style
# linkage; keep every body, signature and public data layout unchanged.
run env MEH_BACKEND=llvm "$compiler" emit-ir "$work/host/main.meh" --stdlib "$stdlib" --target linux/amd64 --runtime full --shared-runtime embedded --static-runtime --static-stdlib -O debug --force -o "$work/runtime.ll"
run ruby -e 'source=File.read(ARGV[0]); File.write(ARGV[1],source.gsub(/^define internal (?=[^\n]*@mehfn\.)/,"define "))' "$work/runtime.ll" "$work/provider.ll"
for level in 0 2; do
 # Fold disabled sanitiser branches before O0 code generation, so inert
 # runtime wrappers do not acquire a dependency on the TSAN library.
 passes=sccp,simplifycfg,verify; if [ "$level" = 2 ]; then passes='default<O2>,verify'; fi
 run "${LLVM_OPT:-opt}" "--passes=$passes" "$work/provider.ll" -o "$work/provider.bc"
 run "${LLVM_LLC:-llc}" -O"$level" -filetype=obj -relocation-model=pic "$work/provider.bc" -o "$work/provider-$level.o"
done
set --
for name in context_linux_x86_64 errno_alias_linux_x86_64 bridge_alias_linux_x86_64 syscall_linux_x86_64 callback_address_linux_x86_64 crc32_available_linux_x86_64 crc32_native_linux_x86_64 crc32_update_linux_x86_64 profile_linux_x86_64; do
 run "${AMD64_RAW_CLANG:-clang}" --target=x86_64-unknown-linux-gnu -c "$stdlib/runtime/asm/$name.s" -o "$work/$name.o"
 set -- "$@" "$work/$name.o"
done
run "${AMD64_RAW_CLANG:-clang}" --target=x86_64-unknown-linux-gnu -c "$stdlib/os/asm/signal_linux_x86_64.s" -o "$work/signal_linux_x86_64.o"
set -- "$@" "$work/signal_linux_x86_64.o"
driver() {
 # A cross runner must link libm/libdl and set MEH_LEAK=1, MEHPROCS=1.
 if [ -n "${AMD64_FORMAT_RUNNER:-}" ]; then run "$AMD64_FORMAT_RUNNER" "$1" "$work/driver.c";
 else
  run "${CC:-cc}" -std=c11 -O2 -Wall -Wextra -Werror -pthread "$work/driver.c" "$1" -lm -ldl -o "$work/check"
  run env MEHPROCS=1 MEH_LEAK=1 "$work/check"
 fi
}
for pipeline in legacy local registers; do
 run native MEH_BACKEND_OBJECT_ONLY=1 MEH_AMD64_PIPELINE="$pipeline" "$compiler" build "$work/probe/main.meh" --stdlib "$stdlib" --target linux/amd64 --runtime full --force -o "$work/formatprobe.o"
 run native MEH_BACKEND_OBJECT_ONLY=1 MEH_AMD64_PIPELINE="$pipeline" "$compiler" build "$work/declarations/main.meh" --stdlib "$stdlib" --target linux/amd64 --runtime full --force -o "$work/declaredshadow.o"
 for level in 0 2; do
  run "${AMD64_FREESTANDING_LD:-ld.lld}" -r "$work/formatprobe.o" "$work/declaredshadow.o" "$work/provider-$level.o" "$@" -o "$work/combined.o"
  driver "$work/combined.o"
  printf "meh leak report: 0 object(s) never freed (0 bytes total)\n" > "$work/expected.log"
  if ! cmp "$work/expected.log" "$work/command.log"; then cat "$work/command.log" >&2; exit 1; fi
  printf 'PASS native hosted operations with fresh LLVM runtime: %s LLVM O%s\n' "$pipeline" "$level"
 done
done
version=$("$compiler" --version)
run ruby "$fixture/buffer_runtime.rb" "$stdlib" "$work" "$version" "$work/provider.ll"
run "${AMD64_RAW_CLANG:-clang}" --target=x86_64-unknown-linux-gnu -c "$work/buffer-support.s" -o "$work/buffer-support.o"
for level in 0 2; do
 passes=sccp,simplifycfg,verify; if [ "$level" = 2 ]; then passes='default<O2>,verify'; fi
 run "${LLVM_OPT:-opt}" "--passes=$passes" "$work/without-buffers.ll" -o "$work/provider.bc"
 run "${LLVM_LLC:-llc}" -O"$level" -filetype=obj -relocation-model=pic "$work/provider.bc" -o "$work/without-buffers-$level.o"
done
for pipeline in legacy local registers; do
 run native MEH_BACKEND_OBJECT_ONLY=1 MEH_AMD64_PIPELINE="$pipeline" "$compiler" build "$work/buffer-provider/main.meh" --stdlib "$work/buffer-stdlib" --target linux/amd64 --runtime full --force -o "$work/nativeBuffer.o"
 for level in 0 2; do
  run "${AMD64_FREESTANDING_LD:-ld.lld}" -r "$work/formatprobe.o" "$work/declaredshadow.o" "$work/without-buffers-$level.o" "$work/nativeBuffer.o" "$work/buffer-support.o" "$@" -o "$work/combined.o"
  driver "$work/combined.o"
  if ! cmp "$work/expected.log" "$work/command.log"; then cat "$work/command.log" >&2; exit 1; fi
  printf 'PASS production native buffer provider: %s LLVM O%s dependencies\n' "$pipeline" "$level"
 done
done
mkdir "$work/list-contract"
printf '@inc runtime\nfn Probe() { _=runtimeEnvironment() }\n' > "$work/list-contract/main.meh"
while IFS= read -r declaration; do
 printf '@mod runtime\n%s\n' "$declaration" > "$work/buffer-stdlib/runtime/list-contract.meh"
 rm -f "$work/rejected-list.o"
 if native MEH_BACKEND_OBJECT_ONLY=1 "$compiler" build "$work/list-contract/main.meh" --stdlib "$work/buffer-stdlib" --target linux/amd64 --runtime full --force -o "$work/rejected-list.o" > "$work/rejected.log" 2>&1; then
  printf 'Incompatible environment enumeration provider was accepted\n' >&2; exit 1
 fi
 if ! grep -F 'native environment enumeration requires its analysed owned string-list contract' "$work/rejected.log" > /dev/null || [ -e "$work/rejected-list.o" ]; then cat "$work/rejected.log" >&2; exit 1; fi
done <<'CONTRACTS'
fn runtimeEnvironment() []int64 { ret [int64(7)] }
@manual fn runtimeEnvironment() []string { ret ["value"] }
CONTRACTS
mkdir "$work/embedded-stdlib" "$work/embedded-contract"
for dependency in "$stdlib"/*; do
 name=${dependency##*/}
 if [ "$name" = runtime ]; then cp -R "$dependency" "$work/embedded-stdlib/";
 else ln -s "$dependency" "$work/embedded-stdlib/$name"; fi
done
printf '@inc runtime\nfn Probe(path:string) bool { ret runtimeEmbedExists(path) }\n' > "$work/embedded-contract/main.meh"
while IFS='|' read -r declaration diagnostic; do
 run ruby -e 'path,declaration=ARGV; count=0; source=File.read(path).gsub(/^(?:@manual )?fn runtimeEmbeddedFilesAddress\(\)[^\n]*/) { count+=1; declaration }; abort "expected one embedded address provider" unless count==1; File.write(path,source)' "$work/embedded-stdlib/runtime/embed.meh" "$declaration"
 rm -f "$work/rejected-embedded.o"
 if native MEH_BACKEND_OBJECT_ONLY=1 "$compiler" build "$work/embedded-contract/main.meh" --stdlib "$work/embedded-stdlib" --target linux/amd64 --runtime full --force -o "$work/rejected-embedded.o" > "$work/rejected.log" 2>&1; then
  printf 'Incompatible embedded registry provider was accepted\n' >&2; exit 1
 fi
 if ! grep -F "$diagnostic" "$work/rejected.log" > /dev/null || [ -e "$work/rejected-embedded.o" ]; then cat "$work/rejected.log" >&2; exit 1; fi
done <<'CONTRACTS'
fn runtimeEmbeddedFilesAddress() int64 { ret 0 }|native embedded registry address provider has an incompatible signature
@manual fn runtimeEmbeddedFilesAddress() uint64 { ret uint64(0) }|native embedded registry requires a matching address provider
CONTRACTS
printf '@inc runtime\nfn Probe() { syscallDescriptorLock(); syscallDescriptorUnlock() }\n' > "$work/embedded-contract/main.meh"
while IFS= read -r declaration; do
 run ruby -e 'input,output,declaration=ARGV; count=0; source=File.read(input).gsub(/^fn syscallDescriptorLock\(\)\n\{\n.*?^}/m) { count+=1; declaration }; abort "expected one descriptor lock" unless count==1; File.write(output,source)' "$stdlib/runtime/descriptor_gate.meh" "$work/embedded-stdlib/runtime/descriptor_gate.meh" "$declaration"
 rm -f "$work/rejected-descriptor.o"
 if native MEH_BACKEND_OBJECT_ONLY=1 "$compiler" build "$work/embedded-contract/main.meh" --stdlib "$work/embedded-stdlib" --target linux/amd64 --runtime full --force -o "$work/rejected-descriptor.o" > "$work/rejected.log" 2>&1; then
  printf 'Incompatible descriptor gate provider was accepted\n' >&2; exit 1
 fi
 if ! grep -F 'native descriptor gates require their analysed automatic void contract' "$work/rejected.log" > /dev/null || [ -e "$work/rejected-descriptor.o" ]; then cat "$work/rejected.log" >&2; exit 1; fi
done <<'CONTRACTS'
fn syscallDescriptorLock() int64 { ret 1 }
@manual fn syscallDescriptorLock() {}
CONTRACTS
cp "$stdlib/runtime/embed.meh" "$work/embedded-stdlib/runtime/embed.meh"
cp "$stdlib/runtime/descriptor_gate.meh" "$work/embedded-stdlib/runtime/descriptor_gate.meh"
printf '@inc os\nfn Probe() { os.ProfileStop() }\n' > "$work/embedded-contract/main.meh"
while IFS= read -r declaration; do
 run ruby -e 'input,output,declaration=ARGV; count=0; source=File.read(input).gsub(/^fn profileDisable\(\)\n\{\n.*?^}/m) { count+=1; declaration }; abort "expected one profiler stop" unless count==1; File.write(output,source)' "$stdlib/runtime/profile.meh" "$work/embedded-stdlib/runtime/profile.meh" "$declaration"
 rm -f "$work/rejected-profile.o"
 if native MEH_BACKEND_OBJECT_ONLY=1 "$compiler" build "$work/embedded-contract/main.meh" --stdlib "$work/embedded-stdlib" --target linux/amd64 --runtime full --force -o "$work/rejected-profile.o" > "$work/rejected.log" 2>&1; then
  printf 'Incompatible profiler provider was accepted\n' >&2; exit 1
 fi
 if ! grep -F 'native profiler stop requires its analysed automatic void contract' "$work/rejected.log" > /dev/null || [ -e "$work/rejected-profile.o" ]; then cat "$work/rejected.log" >&2; exit 1; fi
done <<'CONTRACTS'
fn profileDisable() int64 { ret 1 }
@manual fn profileDisable() {}
CONTRACTS
while IFS='|' read -r source diagnostic; do
 printf '%s\n' "$source" > "$work/probe/main.meh"
 for backend in llvm amd64-native; do
  rm -f "$work/analysis-rejected.o"
  if env MEH_BACKEND="$backend" MEH_BACKEND_OBJECT_ONLY=1 "$compiler" build "$work/probe/main.meh" --stdlib "$stdlib" --target linux/amd64 --runtime full --force -o "$work/analysis-rejected.o" > "$work/rejected.log" 2>&1; then
   printf 'Invalid buffer operation was accepted by %s: %s\n' "$backend" "$source" >&2; exit 1
  fi
  if ! grep -F "$diagnostic" "$work/rejected.log" > /dev/null || [ -e "$work/analysis-rejected.o" ]; then cat "$work/rejected.log" >&2; exit 1; fi
 done
done <<'CASES'
@build { println("VALUE=x") } fn Unsupported() string { ret build.MISSING() }|MISSING
@build { println("VALUE=x") } fn Unsupported() string { ret build.VALUE(1) }|build.VALUE() accepts no arguments
@build { println("VALUE=x"); println("VALUE=y") } fn Unsupported() {}|duplicate @build output key 'VALUE'
@build { println("VALUE=x") } @build { println("VALUE=y") } fn Unsupported() {}|duplicate @build output key 'VALUE'
fn Unsupported() { value=new(buffer); value.append([int64(1)]); free(value) }|buffer.append() requires a []byte argument
fn Unsupported() { value=new(buffer); value.appendByte(1.5); free(value) }|buffer.appendByte() requires an integer argument
fn destroy(value:take[buffer]) []byte { free(value); ret [byte(1)] } fn Unsupported() { value=new(buffer); value.append(destroy(value)) }|cannot consume a buffer receiver while evaluating its arguments
fn destroy(value:take[buffer]) int64 { free(value); ret 1 } fn Unsupported() { value=new(buffer); value.appendByte(destroy(value)) }|cannot consume a buffer receiver while evaluating its arguments
fn Unsupported() { value=new(buffer); alias=value; free(alias) }|affine resource cannot be copied
CASES
mkdir "$work/basic"
cp "$fixture/scalar_matches.meh" "$work/basic/main.meh"
cp "$root/tests/toolchain/fixtures/amd64_freestanding/start.S" "$work/basic/start.S"
cp "$root/tests/toolchain/fixtures/amd64_freestanding/kernel.ld" "$work/basic/kernel.ld"
printf '\n@asm none/amd64 "start.S"\nfn KernelMain() int64 { ret ScalarMatchChecks() }\n' >> "$work/basic/main.meh"
cat > "$work/basic-linker" <<'LINK'
#!/bin/sh
set -eu
for argument; do case "$argument" in */mehc-native.o) cp "$argument" "$SCALAR_MATCH_OBJECT";; esac; done
exec "$SCALAR_MATCH_LINKER" "$@"
LINK
chmod +x "$work/basic-linker"
printf '#include <stdint.h>\n#include <stdlib.h>\n#define SCALAR_MATCH_SINGLE 1\n#define SCALAR_MATCH_PREFIX "mehfn."\n' > "$work/basic-driver.c"
cat "$fixture/scalar_matches.inc" >> "$work/basic-driver.c"
printf '\nint main(void) { scalar_matches_controls(); return 0; }\n' >> "$work/basic-driver.c"
export SCALAR_MATCH_OBJECT="$work/basic-matches.o" SCALAR_MATCH_LINKER="${AMD64_FREESTANDING_LD:-ld.lld}"
for pipeline in legacy local registers; do
 run native MEH_BACKEND_OBJECT_ONLY= MEH_AMD64_PIPELINE="$pipeline" CC="${AMD64_RAW_CLANG:-clang}" "$compiler" build "$work/basic/main.meh" --stdlib "$stdlib" --target none/amd64 --freestanding --runtime basic --linker "$work/basic-linker" --linker-script "$work/basic/kernel.ld" --force -o "$work/basic-program"
 if [ -n "${AMD64_EXECUTABLE_RUNNER:-}" ]; then run "$AMD64_EXECUTABLE_RUNNER" "$work/basic-program.elf"; else run "$work/basic-program.elf"; fi
 if [ -n "${AMD64_FORMAT_RUNNER:-}" ]; then run "$AMD64_FORMAT_RUNNER" "$work/basic-matches.o" "$work/basic-driver.c";
 else run "${CC:-cc}" -std=c11 -O2 -Wall -Wextra -Werror "$work/basic-driver.c" "$work/basic-matches.o" -o "$work/basic-check"; run "$work/basic-check"; fi
 printf 'PASS native basic scalar matches: %s\n' "$pipeline"
done
while IFS='|' read -r source diagnostic; do
 printf '%s\n' "$source" > "$work/probe/main.meh"
 if native MEH_BACKEND_OBJECT_ONLY=1 "$compiler" build "$work/probe/main.meh" --stdlib "$stdlib" --target linux/amd64 --runtime full --force -o "$work/rejected.o" > "$work/rejected.log" 2>&1; then
  printf 'Unsupported native hosted case was accepted: %s\n' "$source" >&2; exit 1
 fi
 if ! grep -F "$diagnostic" "$work/rejected.log" > /dev/null || [ -e "$work/rejected.o" ]; then cat "$work/rejected.log" >&2; exit 1; fi
done <<'CASES'
fn Unsupported() { exit(1.5) }|native exit requires an integer status
mut Text:string="" mut Problem:error=nil @manual fn Unsupported() { Text,Problem="changed",nil }|native managed global updates require automatic ownership
interface Result { fn read() int64 } interface View { fn read() Result,int64 } fn Unsupported(value:borrow[View]) {}|native interface result pairs require multi-lane return storage
interface View { fn read() int64 } struct Payload { view:View } fn Unsupported(value:Payload) {}|minimal record fields require scalar values or plain records
fn Unsupported() { _=new([]chan[int64]) }|native list runtime-handle elements require resource ownership lowering
fn Unsupported() { _=new([]mutex) }|native list runtime-handle elements require resource ownership lowering
fn Unsupported() { _=new([]waitgroup) }|native list runtime-handle elements require resource ownership lowering
fn Unsupported() { _=new(map[string]chan[int64]) }|native map runtime-handle entries require resource ownership lowering
fn Unsupported() { _=new(map[string]mutex) }|native map runtime-handle entries require resource ownership lowering
fn Unsupported() { _=new(map[string]waitgroup) }|native map runtime-handle entries require resource ownership lowering
fn Unsupported(value:chan[int64]) any { ret value }|native boxed runtime handles require resource ownership lowering
fn Unsupported(value:mutex) any { ret value }|native boxed runtime handles require resource ownership lowering
fn Unsupported(value:waitgroup) any { ret value }|native boxed runtime handles require resource ownership lowering
fn Unsupported(value:waitgroup) { value.join() }|expression requires a supported analysed scalar type
fn Unsupported(value:mutex) { value.lock() }|expression requires a supported analysed scalar type
fn Unsupported(value:chan[int64]) { value.send(1) }|expression requires a supported analysed scalar type
fn Unsupported() { _=new(mutex) }|unsupported expression
fn Unsupported() { _=new(waitgroup) }|unsupported expression
fn Unsupported() { _=new(chan[int64],1) }|unsupported expression
struct Payload { values:set[int64] } fn Unsupported(value:Payload) {}|native C set-record boundaries are not yet supported
struct Payload { values:set[int64] } fn Unsupported() Payload { ret new Payload }|native C set-record boundaries are not yet supported
struct Payload { values:set[int64] } extern fn Foreign(value:Payload); fn Unsupported() { Foreign(new Payload) }|native C set-record boundaries are not yet supported
struct Payload { values:set[int64] } extern fn Foreign() Payload; fn Unsupported() { _=Foreign() }|native C set-record boundaries are not yet supported
fn result() int64,error { ret 1,nil } fn Unsupported() { match result() { OK(first): _=first; OK(second): _=second; Err(_): {} } }|native result matches require distinct OK and Err arms
struct Payload { value:int64 } fn result() Payload,error { ret new Payload,nil } fn Unsupported() { match result() { OK(value): _=value; Err(_): {} } }|native result match values require scalar or supported reference lanes
class RecursiveMap { children:map[string]RecursiveMap } fn Unsupported() { _=new RecursiveMap }|recursive calls require runtime stack growth
fn Unsupported(value:int64) { match value { default: {}; ?: {} } }|match requires at most one default case
fn Unsupported(value:int64) { match value { case "wrong": {} } }|match case value string cannot be compared
class MatchPayload { value:int64 } fn Unsupported(value:MatchPayload) { match value { case nil: {} } }|native value matches require scalar or string subjects
@manual fn Unsupported() { match "value" { case "value": {} } }|native string matches require automatic ownership
@manual fn Unsupported(value:buffer) { value.freeze() }|native buffer freeze requires automatic list ownership
class BufferEscape { value:buffer } fn makeBufferEscape() BufferEscape { ret new BufferEscape } fn Unsupported() buffer { ret makeBufferEscape().value }|native buffer handles from temporary classes require a scoped buffer operation
fn Unsupported() { AnyForeign(1) } extern fn AnyForeign(value:any)|native C any arguments require pair ownership lowering
fn Unsupported() { _=AnyForeign() } extern fn AnyForeign() any|native C any results require pair ownership lowering
class BorrowedAny { value:borrow[any] } fn Unsupported() { _=new BorrowedAny }|native owned class fields require ordinary ownership
fn Unsupported() any,int64 { ret 1,2 }|native callable result pairs require multi-lane return storage
CASES
[ ! -s "$work/denied.log" ] || { cat "$work/denied.log" >&2; exit 1; }
# Keep this LLVM limitation explicit: it is not an execution pass. Native
# nested case captures are executed above with independent C observations.
mkdir "$work/llvm-reject"
cat > "$work/llvm-reject/main.meh" <<'MEH'
class Payload { value:int64 }
fn result() Payload,error { ret new Payload,nil }
fn Unsupported() { for i=0; i<1; i+=1 { match result() { OK(value): defer each { _=value.value }; Err(_): {} } } }
MEH
if env MEH_BACKEND=llvm "$compiler" emit-ir "$work/llvm-reject/main.meh" --stdlib "$stdlib" --target linux/amd64 --runtime full --shared-runtime embedded --static-runtime --static-stdlib -O debug --force -o "$work/llvm-rejected.ll" > "$work/llvm-rejected.log" 2>&1; then
 printf 'LLVM nested defer-each capture limitation changed; update its control\n' >&2; exit 1
fi
if ! grep -F 'defer each cannot capture a nested block local' "$work/llvm-rejected.log" > /dev/null || [ -e "$work/llvm-rejected.ll" ]; then cat "$work/llvm-rejected.log" >&2; exit 1; fi

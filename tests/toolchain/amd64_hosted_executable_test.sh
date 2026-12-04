#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?fresh compiler required}; stdlib=${2:-$root/stdlib}
timeout_tool=$(command -v gtimeout || command -v timeout || true)
[ -n "$timeout_tool" ] || { printf 'Hosted controls require timeout\n' >&2; exit 1; }
work=$(mktemp -d "${TMPDIR:-/tmp/meh-build}/meh-amd64-hosted.XXXXXX")
cleanup() { result=$?; if [ "$result" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$work"; else printf 'Hosted artefacts: %s\n' "$work" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
run() { if ! "$@" > "$work/command.log" 2>&1; then cat "$work/command.log" >&2; exit 1; fi; }
fixture="$root/tests/toolchain/fixtures/amd64_hosted"
mkdir "$work/project" "$work/control" "$work/deny" "$work/llvm"
mkdir "$work/llvm/bin"
cp "$fixture/main.meh" "$work/project/"; cp -R "$fixture/imported" "$work/project/"
cat > "$work/project/mehkfile" <<'MEH'
@inc mehk
fn targets()
{
	p=mehk.Project("example.test/amd64-hosted")
	b=p.Binary("programme")
	b.Source(".")
	mehk.AddProject(p)
}
MEH
: > "$work/control/mehkfile"
printf '#!/bin/sh\nprintf "%%s\\n" "$0" >> "$MEH_DENIED_TOOL_LOG"\nexit 97\n' > "$work/deny/blocked"
chmod +x "$work/deny/blocked"
for tool in opt llc llvm-as llvm-link llvm-extract; do ln -s blocked "$work/deny/$tool"; done
# The selected C driver and target strip tool must also bypass LLVM discovery.
for tool in clang clang++ llvm-strip llvm-ar opt llc llvm-as llvm-link llvm-extract; do ln -s "$work/deny/blocked" "$work/llvm/bin/$tool"; done
# Custom runners must forward these values, MEHPROCS, MEH_MEMORY_STATS and signal exit statuses.
export MEH_LEAK=0 MEH_STACK_SIZE=16384 MEH_ARENA=1
export MEH_CACHE_DIR="$work/cache" MEH_DENIED_TOOL_LOG="$work/denied.log" MEH_HOSTED_VALUE='from environment'
target=${AMD64_HOSTED_TARGET:-linux/amd64}
linker=${AMD64_HOSTED_LINKER:-}
darwin=false
case "$target" in darwin/amd64|darwin/x86_64) darwin=true;; esac
build() (
 # Keep the fixture's scheduler and diagnostic settings out of the compiler.
 unset MEH_STACK_SIZE MEH_ARENA MEH_LEAK MEH_MEMORY_STATS MEHPROCS
 source=$1; output=$2; shift 2
 set -- build "$source" --stdlib "$stdlib" --target "$target" --runtime "${runtime_mode:-full}" --static-stdlib --force -o "$output" "$@"
 if [ "${runtime_link:-embedded}" = embedded ]; then set -- "$@" --static-runtime
 else set -- "$@" --shared-runtime external; fi
 if [ -n "${AMD64_HOSTED_CC:-}" ]; then set -- "$@" --cc "$AMD64_HOSTED_CC"; fi
 if [ -n "${AMD64_HOSTED_SYSROOT:-}" ]; then set -- "$@" --sysroot "$AMD64_HOSTED_SYSROOT"; fi
 if [ -n "$linker" ]; then set -- "$@" --linker "$linker"; fi
 if [ "${AMD64_HOSTED_STATIC:-}" = 1 ]; then set -- "$@" --static; fi
 env PATH="$work/deny:$PATH" MEH_LLVM_PREFIX="$work/llvm" STRIP="${AMD64_HOSTED_STRIP:-${STRIP:-}}" MEH_BACKEND=amd64-native MEH_AMD64_CALLABLE_ABI="$abi" MEH_AMD64_PIPELINE="$pipeline" "$compiler" "$@"
)
capture() {
 image=$1; shift
 if $darwin; then
  ruby -e 'abort "expected a macOS amd64 executable" unless File.binread(ARGV[0],16).unpack("V4").values_at(0,1,3)==[0xfeedfacf,0x01000007,2]' "$image"
 else
  ruby "$fixture/check_elf.rb" "$image" "$target"
 fi
 result=0
 if [ -n "${AMD64_HOSTED_RUNNER:-}" ]; then "$timeout_tool" -k 5 20 "$AMD64_HOSTED_RUNNER" "$image" "$@" > "$work/stdout" 2> "$work/stderr" || result=$?
 elif $darwin; then "$timeout_tool" -k 5 20 /usr/bin/arch -x86_64 "$image" "$@" > "$work/stdout" 2> "$work/stderr" || result=$?
 else "$timeout_tool" -k 5 20 "$image" "$@" > "$work/stdout" 2> "$work/stderr" || result=$?; fi
}
execute() {
 image=$1; wanted=$2; stdout=$3; stderr=$4; shift 4
 capture "$image" "$@"
 if [ "$result" != "$wanted" ] || ! cmp -s "$stdout" "$work/stdout" || ! cmp -s "$stderr" "$work/stderr"; then
  printf 'Hosted execution status %s, expected %s\n' "$result" "$wanted" >&2
  cat "$work/stdout" "$work/stderr" >&2; exit 1
 fi
}
execute_workers() (
 export MEHPROCS="$2"
 {
  if [ "$#" -gt 2 ]; then printf '%s\n' "$3"; fi
  printf 'workers %s\n' "$MEHPROCS"
 } > "$work/workers-expected"
 execute "$1" 0 "$work/workers-expected" "$work/leak-expected"
)
tuple_list_balance() (
 export MEH_LEAK=1 MEH_MEMORY_STATS=1 MEHPROCS=1
 capture "$work/tuple-list-cancellation" "$1" "$2"
 if [ "$result" != 0 ] || [ -s "$work/stdout" ] || ! grep -Fxq -f "$work/leak-expected" "$work/stderr"; then
  printf 'Tuple list %s/%s exited with status %s\n' "$1" "$2" "$result" >&2
  cat "$work/stdout" "$work/stderr" >&2
  exit 1
 fi
 awk '/^meh memory stats: / {
  rows++
  for (i = 1; i <= NF; i++) {
   split($i, field, "=")
   if (field[1] == "raw_allocs") allocations = field[2]
   if (field[1] == "raw_frees") frees = field[2]
  }
 } END {
  if (rows != 1 || allocations == "" || frees == "") exit 1
  print allocations - frees
 }' "$work/stderr"
)
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$work/leak-expected"
: > "$work/empty"; printf 'hosted two words å\n' > "$work/expected"
abi=checked
# Static provider requests must agree between plans and actual directory builds.
while IFS='|' read -r flags static; do
 if $darwin && [ "$static" = true ]; then continue; fi
 set -- $flags
 if [ -n "${AMD64_HOSTED_SYSROOT:-}" ]; then set -- "$@" --sysroot "$AMD64_HOSTED_SYSROOT"; fi
 if ! env MEH_BACKEND=amd64-native "$compiler" plan "$work/project" --stdlib "$stdlib" --target "$target" --runtime full --json "$@" > "$work/plan.json" 2> "$work/plan.log"; then
  cat "$work/plan.log" >&2; exit 1
 fi
 ruby -rjson - "$work/plan.json" "$static" <<'RUBY'
configuration=JSON.parse(File.read(ARGV[0])).fetch('projects')[0].fetch('targets')[0].fetch('configuration')
{'sharedRuntime'=>'embedded','stdlibLink'=>'embedded','static'=>ARGV[1]}.each do |key,value|
 abort "wrong #{key}: #{configuration.fetch(key)}" unless configuration.fetch(key).fetch('value')==value
end
RUBY
done <<'CASES'
--static-runtime --static-stdlib|false
--static|true
--shared-runtime embedded --static-stdlib|false
CASES
printf 'preserved output\n' > "$work/preserved"
while IFS='|' read -r flags diagnostic; do
 set -- $flags
 cp "$work/preserved" "$work/rejected"
 if [ -n "${AMD64_HOSTED_SYSROOT:-}" ]; then set -- "$@" --sysroot "$AMD64_HOSTED_SYSROOT"; fi
 if env MEH_BACKEND=amd64-native MEH_AMD64_CALLABLE_ABI=checked "$compiler" build "$work/project" --stdlib "$stdlib" --target "$target" --runtime full "$@" -o "$work/rejected" > "$work/reject.log" 2>&1; then
  printf 'Conflicting runtime policy was accepted: %s\n' "$flags" >&2; exit 1
 fi
 grep -Fq -- "$diagnostic" "$work/reject.log" || { cat "$work/reject.log" >&2; exit 1; }
 cmp "$work/preserved" "$work/rejected"
done <<'CASES'
--static --shared-runtime external|--static cannot be combined with --shared-runtime external
--static-runtime|a shared standard library requires a shared Meh runtime
CASES
printf 'PASS native hosted plan provider selection and conflicting runtime policy\n'
cat > "$work/control/main.meh" <<'MEH'
@inc test/benchmark

fn main() int
{
	if benchmark.CoroPoolStart() != 3 { ret 1 }
	if benchmark.CoroPoolWake() != 3 { ret 2 }
	ret 0
}
MEH
pipeline=registers
run build "$work/control/main.meh" "$work/pool"
( export MEHPROCS=4; execute "$work/pool" 0 "$work/empty" "$work/empty" )
printf 'PASS native hosted pool controls initialise the scheduler without a spawn\n'
for pipeline in legacy local registers; do
 run build "$work/project" "$work/programme"
 execute "$work/programme" 37 "$work/expected" "$work/empty" 'two words' 'å'
 MEH_LEAK=1; export MEH_LEAK
 execute "$work/programme" 37 "$work/expected" "$work/leak-expected" 'two words' 'å'
 MEH_LEAK=0; export MEH_LEAK
 printf 'PASS native hosted startup, argv, environment, imports, records and ownership: %s\n' "$pipeline"
 for startup in plain scheduler; do
 while IFS='|' read -r body status; do
  printf '%b\n' "$body" > "$work/control/template.meh"
  if [ "$startup" = scheduler ]; then sed 's/STARTUP/channel=new(chan[int64]); close(channel); free(channel);/' "$work/control/template.meh" > "$work/control/main.meh"
  else sed 's/STARTUP//' "$work/control/template.meh" > "$work/control/main.meh"; fi
  rm "$work/control/template.meh"
  run build "$work/control/main.meh" "$work/control-image"
  execute "$work/control-image" "$status" "$work/empty" "$work/empty"
 done <<'CASES'
@mod voidmain\nfn main() { STARTUP }|0
fn status() int8 { ret -128 }\nfn main() int { STARTUP value=int(status()); if value!=-128 { ret 1 }; ret value }|128
fn status() uint64 { ret 18446744073709551615 }\nfn main() int { STARTUP value=int(status()); if value!=-1 { ret 1 }; ret value }|255
CASES
 printf 'PASS native hosted void main and exit status from narrow signed and wide unsigned calls: %s %s\n' "$pipeline" "$startup"
 done
 printf 'fn main() { channel=new(chan[int64]); _=<-channel }\n' > "$work/control/main.meh"
 run build "$work/control/main.meh" "$work/deadlock"
 capture "$work/deadlock"
 if [ "$result" != 134 ] || [ -s "$work/stdout" ] || ! grep -Fq 'runtime: deadlock detected, 1 coroutine(s) blocked:' "$work/stderr" || ! grep -Fq 'receiving from a channel' "$work/stderr"; then
  cat "$work/stdout" "$work/stderr" >&2; printf 'Hosted channel deadlock status %s, expected 134\n' "$result" >&2; exit 1
 fi
 printf 'PASS native hosted channel deadlock detection: %s\n' "$pipeline"
 run build "$fixture/script/main.meh" "$work/script"
 printf 'script 15\ndone 3\n' > "$work/script-expected"
 MEH_LEAK=1; export MEH_LEAK
 execute "$work/script" 0 "$work/script-expected" "$work/leak-expected"
 MEH_LEAK=0; export MEH_LEAK
 printf 'PASS native top-level script imports, locals, ownership and deferred cleanup: %s\n' "$pipeline"
 run build "$fixture/interface_maps/main.meh" "$work/interface-maps"
 MEH_LEAK=1 execute "$work/interface-maps" 0 "$work/empty" "$work/leak-expected"
 printf 'PASS native interface map ownership, updates and iteration: %s\n' "$pipeline"
 run build "$fixture/tuple_lists/main.meh" "$work/tuple-lists"
 MEH_LEAK=1 execute "$work/tuple-lists" 0 "$work/empty" "$work/leak-expected"
 printf 'PASS native tuple list ownership, indexing, updates and slicing: %s\n' "$pipeline"
 run build "$fixture/record_channels/main.meh" "$work/record-channels"
 MEH_LEAK=1 execute "$work/record-channels" 0 "$work/empty" "$work/leak-expected"
 printf 'PASS native record channel ownership and destruction without spawning: %s\n' "$pipeline"
 run build "$fixture/tuple_list_cancellation/main.meh" "$work/tuple-list-cancellation"
 for mode in resume cancel; do
  baseline=$(tuple_list_balance plain "$mode")
  for shape in local literal index nested teardown; do
   balance=$(tuple_list_balance "$shape" "$mode")
   if [ "$balance" != "$baseline" ]; then
    printf 'Tuple list %s/%s has raw allocation balance %s, expected %s\n' "$shape" "$mode" "$balance" "$baseline" >&2
    exit 1
   fi
  done
 done
 printf 'PASS native tuple list cancellation and raw allocation balance: %s\n' "$pipeline"
 if ! $darwin; then
  run build "$fixture/interface_map_cancellation/main.meh" "$work/interface-map-cancellation"
  MEH_LEAK=1 execute "$work/interface-map-cancellation" 0 "$work/empty" "$work/leak-expected"
  printf 'PASS native interface map cleanup on return and cancellation: %s\n' "$pipeline"
 fi
 run build "$fixture/script_coroutines/main.meh" "$work/script-coroutines"
 run build "$fixture/coroutines/main.meh" "$work/coroutines"
 MEH_LEAK=1; export MEH_LEAK
 run build "$fixture/bmp_config/main.meh" "$work/bmp-config"
 execute "$work/bmp-config" 0 "$work/empty" "$work/leak-expected"
 printf 'PASS native BMP header reads through an interface with a record result: %s\n' "$pipeline"
 run build "$fixture/record_map_values/main.meh" "$work/record-map-values"
 execute_workers "$work/record-map-values" 1
 printf 'PASS native map record copies, defaults, iteration and cleanup: %s\n' "$pipeline"
 run build "$root/tests/toolchain/fixtures/coroutine_rune_record_lifetimes/main.meh" "$work/rune-record-lifetimes"
 execute_workers "$work/rune-record-lifetimes" 2
 printf 'PASS native rune iteration and nested record stores in suspending code: %s\n' "$pipeline"
 run build "$fixture/arm64_assembly/main.meh" "$work/arm64-assembly"
 execute_workers "$work/arm64-assembly" 2
 printf 'PASS native ARM64 assembly from a hosted AMD64 coroutine programme: %s\n' "$pipeline"
 run build "$fixture/record_callable/main.meh" "$work/record-callable"
 execute_workers "$work/record-callable" 1
 printf 'PASS native callable record arguments preserve value semantics: %s\n' "$pipeline"
 run build "$fixture/record_interface/main.meh" "$work/record-interface"
 execute_workers "$work/record-interface" 1
 printf 'PASS native interface record arguments and results preserve value semantics: %s\n' "$pipeline"
 run build "$fixture/tuple_interface/main.meh" "$work/tuple-interface"
 MEH_LEAK=1 execute_workers "$work/tuple-interface" 1
 printf 'PASS native interface tuples preserve both words of each interface result: %s\n' "$pipeline"
 run build "$fixture/target_guard_cancellation/main.meh" "$work/target-guard-cancellation"
 execute_workers "$work/target-guard-cancellation" 2
 printf 'PASS AMD64 target guards in suspending code: %s\n' "$pipeline"
 for workers in 2 4 10; do
  execute_workers "$work/script-coroutines" "$workers"
  printf 'PASS native top-level coroutine ownership and cancellation: %s workers=%s\n' "$pipeline" "$workers"
  execute_workers "$work/coroutines" "$workers"
  printf 'PASS native hosted scalar coroutines, mixed ABI, scope exits, stack growth, cancellation and detachment: %s workers=%s\n' "$pipeline" "$workers"
 done
 for owners in owned_strings owned_arguments owned_collections string_channels managed_channels tuple_map_cancellation indirect_spawn crypto_coroutine class_list_owners callable_field_cancellation local_pair_cancellation record_cancellation byte_view_cancellation coroutine_string_operand_lifetimes closure_cancellation callable_results_cancellation string_tuple_cancellation parallel_assignment_cancellation map_replacement map_mutation_cancellation list_mutation_cancellation managed_list_cancellation coroutine_defer_lifetimes coroutine_multi_return_lifetimes coroutine_constructor_lifetimes coroutine_capture_lifetimes interface_constructor_cancellation borrowed_method_collections interface_call_arguments iteration_cancellation coroutine_map_read_lifetimes coroutine_any_map_read_lifetimes list_append_cancellation indexed_list_append_cancellation nested_map_cancellation deep_collections_cancellation nested_list_cancellation coroutine_nested_read_lifetimes runtime_call_cancellation coroutine_identity_lifetimes coroutine_format_lifetimes coroutine_template_lifetimes coroutine_scalar_union_lifetimes coroutine_syntax_list_lifetimes coroutine_affine_buffer_lifetimes coroutine_callable_list_lifetimes coroutine_global_lifetimes coroutine_byte_string_lifetimes coroutine_record_list_lifetimes coroutine_buffer_field_lifetimes coroutine_string_range_lifetimes coroutine_computed_mutation coroutine_literal_record_lifetimes coroutine_field_conversion_lifetimes coroutine_append_lifetimes coroutine_weak_field_lifetimes coroutine_list_slice_lifetimes coroutine_record_owner_store coroutine_nested_owner_lifetimes coroutine_discard_lifetimes coroutine_map_presence_lifetimes process_calls embed_assets; do
  source="$fixture/$owners/main.meh"
  case "$owners" in coroutine_*) source="$root/tests/toolchain/fixtures/$owners/main.meh" ;; esac
  run build "$source" "$work/$owners"
  worker_counts='2 4 10'
  case "$owners" in coroutine_capture_lifetimes|managed_channels|indirect_spawn) worker_counts="1 $worker_counts";; esac
  for arena in 1 0; do
   MEH_ARENA=$arena; export MEH_ARENA
   for workers in $worker_counts; do
    if [ "$owners" = coroutine_format_lifetimes ]; then
     execute_workers "$work/$owners" "$workers" '41 -> 7 #17'
    else
     execute_workers "$work/$owners" "$workers"
    fi
    printf 'PASS native coroutine %s: %s workers=%s arena=%s\n' "$owners" "$pipeline" "$workers" "$arena"
   done
  done
 done
 MEH_ARENA=1; export MEH_ARENA
 MEH_LEAK=0; export MEH_LEAK
done
run build "$fixture/main.meh" "$work/assembly" --emit-asm
grep -Fxq '.intel_syntax noprefix' "$work/assembly.s"
if $darwin; then
 [ "$(grep -Fxc '"_meh.stack.check":' "$work/assembly.s")" = 1 ]
 grep -Fq 'call "_meh.stack.check"' "$work/assembly.s"
 grep -Fq 'jmp "_meh_morestack"' "$work/assembly.s"
 [ "$(grep -Fxc '"_meh.callable.check":' "$work/assembly.s")" = 1 ]
 grep -Fq 'call "_meh.callable.check"' "$work/assembly.s"
fi
execute "$work/assembly" 37 "$work/expected" "$work/empty" 'two words' 'å'
printf 'PASS native AMD64 assembly sidecar publication\n'
for policy in none debug balanced size speed aggressive; do
 run build "$fixture/main.meh" "$work/assembly-$policy" --emit-asm --opt "$policy"
 execute "$work/assembly-$policy" 37 "$work/expected" "$work/empty" 'two words' 'å'
done
grep -Fxq '  leave' "$work/assembly-size.s"
printf 'PASS native AMD64 short-circuit conditions in all optimisation policies\n'
debug_fixture="$root/tests/toolchain/fixtures/darwin_arm64_debug_info"
run build "$debug_fixture/main.meh" "$work/debug" --debug-info --emit-asm --strip never
printf '7\n' > "$work/debug-expected"
execute "$work/debug" 0 "$work/debug-expected" "$work/empty"
if $darwin; then
 grep -Fq '.section __DWARF,__debug_line,regular,debug' "$work/debug.s"
 grep -Fq '.section __TEXT,__eh_frame,coalesced' "$work/debug.s"
 run xcrun dwarfdump --verify "$work/debug.dSYM"
else
 grep -Fq '.section ".debug_line", "", @progbits' "$work/debug.s"
 grep -Fq '.section ".eh_frame", "a", @progbits' "$work/debug.s"
fi
printf 'PASS native AMD64 source lines and unwind output\n'
(
 ulimit -c 0
 export MEH_LEAK=0
 arithmetic="$root/tests/toolchain/fixtures/darwin_arm64_ubsan"
 run build "$arithmetic/safe_arithmetic/main.meh" "$work/checked-arithmetic" --sanitize=undefined
 printf '42\n38\n80\n-21\n-9223372036854775808\n9223372036854775807\nminimum multiplication ok\n' > "$work/arithmetic-expected"
 execute "$work/checked-arithmetic" 0 "$work/arithmetic-expected" "$work/empty"
 for overflow in overflow_binary overflow_compound overflow_list_compound; do
  source="$arithmetic/$overflow/main.meh"
  run build "$source" "$work/checked-arithmetic" --sanitize=undefined
  capture "$work/checked-arithmetic"
  line=$(awk '/overflow under test/ { print NR; exit }' "$source")
  if [ "$result" != 134 ] || [ -s "$work/stdout" ] ||
     ! grep -Fxq "runtime: signed integer arithmetic overflow at $source:$line" "$work/stderr" ||
     ! grep -Fq 'runtime: backtrace:' "$work/stderr"; then
   printf 'Incorrect signed arithmetic diagnostic for %s (status %s)\n' "$overflow" "$result" >&2
   cat "$work/stdout" "$work/stderr" >&2; exit 1
  fi
 done
 printf 'PASS native hosted signed arithmetic diagnostics\n'
 source="$work/control/main.meh"
 cat > "$source" <<'MEH'
fn divide(first:bool, divisor:int64) int64
{
	if first { ret 31/divisor }
	ret 47/divisor
}
fn main() int64 { ret divide(len(argv)==0,0) }
MEH
 run build "$source" "$work/division-sites" --opt size
 for line in 3 4; do
  if [ "$line" = 3 ]; then capture "$work/division-sites"; else capture "$work/division-sites" second; fi
  if [ "$result" != 134 ] || ! grep -Fxq "runtime: integer division by zero at $source:$line" "$work/stderr"; then
   cat "$work/stderr" >&2; exit 1
  fi
 done
)
# A release provider must omit telemetry and ignore diagnostic environment
# controls while preserving the same managed operations and hosted startup.
runtime_mode=auto
run build "$work/project" "$work/release"
MEH_LEAK=1; export MEH_LEAK
execute "$work/release" 37 "$work/expected" "$work/empty" 'two words' 'å'
MEH_LEAK=0; export MEH_LEAK
if strings "$work/release" | grep -Eq 'MEH_MEMORY_TRACE|MEH_CORO_TRACE|MEH_PROFILE_OUTPUT|meh leak report:'; then
 printf 'Release executable retained optional runtime diagnostics\n' >&2; exit 1
fi
unset runtime_mode
printf 'PASS native hosted release runtime policy and diagnostic exclusion\n'
if $darwin && [ "$(uname -m)" = arm64 ]; then
 mkdir "$work/shared"
 runtime_link=external
 runtime_mode=auto
 run build "$fixture/main.meh" "$work/shared/release"
 MEH_LEAK=1; export MEH_LEAK
 execute "$work/shared/release" 37 "$work/expected" "$work/empty" 'two words' 'å'
 unset runtime_mode
 run build "$fixture/class_list_owners/main.meh" "$work/shared/full"
 for workers in 2 4 10; do execute_workers "$work/shared/full" "$workers"; done
 MEH_LEAK=0; export MEH_LEAK
 unset runtime_link
 for policy in release full; do
  suffix=; if [ "$policy" = full ]; then suffix=_full; fi
  name="libmeh_runtime$suffix.dylib"
  provider=$(find "$work/shared" -name "$name" -type f)
  test -f "$provider"
  /usr/bin/otool -L "$work/shared/$policy" | grep -Fq "@rpath/$name ("
  /usr/bin/otool -D "$provider" | grep -Fxq "@rpath/$name"
  "$compiler" lib abi "$provider" > "$work/shared/$policy.json"
  grep -q '"runtimeOwnership":"embedded"' "$work/shared/$policy.json"
  if [ "$policy" = release ] && strings "$work/shared/$policy" "$provider" | grep -Eq 'MEH_MEMORY_TRACE|MEH_CORO_TRACE|MEH_PROFILE_OUTPUT|meh leak report:'; then
   printf 'Release shared runtime retained optional diagnostics\n' >&2; exit 1
  fi
 done
 printf 'PASS native hosted macOS release and diagnostic shared runtime providers\n'
fi
# Keep unsupported owner types and unnamed managed operands rejected until
# their cancellation cleanup is implemented alongside named collection homes.
while IFS='|' read -r body diagnostic; do
 printf '%b\n' "$body" > "$work/control/main.meh"
 if build "$work/control/main.meh" "$work/rejected" > "$work/reject.log" 2>&1; then
  printf 'Unsupported coroutine was accepted: %s\n' "$body" >&2; exit 1
 fi
 grep -Fq "$diagnostic" "$work/reject.log" || { cat "$work/reject.log" >&2; exit 1; }
done <<'CASES'
fn worker() int64 { ret 1 }\nfn main() { co worker() }|native coroutine requires a declared void scalar function
fn park(channel:chan[int64]) { _= <-channel }\nfn worker(channel:chan[int64]) { defer { ret }; park(channel) }\nfn main() { channel=new(chan[int64]); co worker(channel) }|coroutine owned frames and deferred cleanup require cancellation lowering (suspension path: main.worker -> main.park ->
fn worker() {}\nfn main() { task=co worker(); detach(task); wait(task) }|use of moved value 'task'
CASES
printf 'PASS native coroutine unsupported results, ownership, deferred cleanup and consumed handle diagnostics\n'
# Failed admission and failed final links must preserve a previously valid image.
cp "$work/programme" "$work/expected-image"
printf 'fn main() int64 { ret 0 }\n' > "$work/control/main.meh"
abi=closed
if build "$work/control/main.meh" "$work/programme" > "$work/reject.log" 2>&1; then printf 'Closed hosted startup was accepted\n' >&2; exit 1; fi
grep -Fq 'native hosted executables require MEH_AMD64_CALLABLE_ABI=checked' "$work/reject.log" || { cat "$work/reject.log" >&2; exit 1; }
cmp "$work/programme" "$work/expected-image"
abi=checked
export MEH_HOSTED_LINK_FAILURE_LOG="$work/link-failure.log"
printf '#!/bin/sh\nprintf "%%s\\n" "$0" >> "$MEH_HOSTED_LINK_FAILURE_LOG"\nexit 91\n' > "$work/linker's failure"; chmod +x "$work/linker's failure"
original_linker=$linker; linker="$work/linker's failure"
if build "$work/control/main.meh" "$work/programme" > "$work/reject.log" 2>&1; then printf 'Failed linker published an image\n' >&2; exit 1; fi
grep -Eq 'linking native (hosted|macOS amd64) executable failed' "$work/reject.log" || { cat "$work/reject.log" >&2; exit 1; }
printf '%s\n' "$linker" > "$work/expected-linker"
cmp "$work/expected-linker" "$work/link-failure.log" || { cat "$work/reject.log" >&2; printf 'Selected linker or argv-zero binding changed\n' >&2; exit 1; }
cmp "$work/programme" "$work/expected-image"; linker=$original_linker
printf 'PASS native hosted admission/link failure preserves output\n'
(
 pipeline=registers
 mkdir "$work/foreign"
 cat > "$work/foreign/mehkfile" <<'MEH'
@inc mehk
fn targets()
{
 p=mehk.Project("example.test/amd64-hosted-foreign")
 b=p.Binary("foreign")
 b.Source("main.meh", "boolean.c")
 mehk.AddProject(p)
}
MEH
 cat > "$work/foreign/main.meh" <<'MEH'
@impl c foreignSigned "narrow.c"
extern fn foreignSigned() int8
extern fn foreignUnsigned() uint8
extern fn foreignBool(b:bool) bool

fn main() int64
{
 if foreignSigned() != -113 or foreignUnsigned() != 251 { ret 1 }
 if foreignBool(true) or !foreignBool(false) { ret 2 }
 ret 37
}
MEH
 cat > "$work/foreign/narrow.c" <<'C'
#include "meh_bridge.h"
int8_t foreignSigned(void) { return -113; }
uint8_t foreignUnsigned(void) { return 251; }
C
 cat > "$work/foreign/boolean.c" <<'C'
#include "meh_bridge.h"
#include <stdlib.h>
bool foreignBool(bool value)
{
 bool *copy = meh_alloc_bytes(sizeof(*copy));
 if (copy == NULL) abort();
 *copy = !value;
 bool result = *copy;
 free(copy);
 return result;
}
C
 printf '#error undeclared C source was compiled\n' > "$work/foreign/unused.c"
 run build "$work/foreign" "$work/foreign-image"
 execute "$work/foreign-image" 37 "$work/empty" "$work/empty"
 cp "$work/foreign-image" "$work/expected-foreign"
 printf '#error broken selected C source\n' > "$work/foreign/boolean.c"
 if build "$work/foreign" "$work/foreign-image" > "$work/reject.log" 2>&1; then
  printf 'Failed C compile published an image\n' >&2; exit 1
 fi
 grep -Fq 'broken selected C source' "$work/reject.log" || { cat "$work/reject.log" >&2; exit 1; }
 cmp "$work/foreign-image" "$work/expected-foreign"
 printf 'PASS native hosted C sources, narrow C results and boolean boundary\n'
 case "$target" in linux/*|*-linux-*|freebsd/*|*-freebsd*)
  run build "$fixture/foreign_tuple_cancellation/main.meh" "$work/foreign-tuple"
  MEH_LEAK=1 execute_workers "$work/foreign-tuple" 1
  MEH_LEAK=1 execute_workers "$work/foreign-tuple" 2
  printf 'PASS native C tuple calls retain managed arguments across operand suspension\n'
 esac
 case "$target" in linux/*|*-linux-*)
  run build "$fixture/foreign_interface_list/main.meh" "$work/foreign-interface-list"
  MEH_LEAK=1 execute_workers "$work/foreign-interface-list" 2
  printf 'PASS native C calls retain interface lists across operand suspension\n'
 esac
)
# Keep the malformed SDK analysable, then exercise startup's exact ABI check.
original_stdlib=$stdlib; cp -R "$stdlib" "$work/stdlib"; stdlib="$work/stdlib"
cp "$stdlib/runtime/host.meh" "$work/host-original.meh"
run ruby - "$stdlib/runtime/host.meh" <<'RUBY'
p=ARGV[0];s=File.read(p)
abort 'missing argument setter' unless s.sub!('fn runtimeSetArgs(argc:int64, argv:uint64)', 'fn runtimeSetArgs(argc:float64, argv:uint64)')
abort 'missing argc store' unless s.sub!('runtimeArgc = argc', 'runtimeArgc = int64(argc)')
File.write(p,s)
RUBY
if build "$work/control/main.meh" "$work/programme" > "$work/reject.log" 2>&1; then printf 'Malformed startup declaration was accepted\n' >&2; exit 1; fi
grep -Fq "native hosted startup requires the selected runtime's ordinary runtimeSetArgs signature" "$work/reject.log" || { cat "$work/reject.log" >&2; exit 1; }
cmp "$work/programme" "$work/expected-image"
mv "$work/host-original.meh" "$stdlib/runtime/host.meh"
run ruby - "$stdlib/runtime/runtime.meh" <<'RUBY'
p=ARGV[0];s=File.read(p)
abort 'missing runtime identity' unless s.sub!(/(fn MehRuntimeABI\(\) int64\s*\{\s*ret )\d+/, '\1-1')
File.write(p,s)
RUBY
run build "$work/control/main.meh" "$work/bad-abi"
printf 'error: incompatible Meh runtime ABI\n' > "$work/abi-error"
execute "$work/bad-abi" 1 "$work/empty" "$work/abi-error"
stdlib=$original_stdlib
printf 'PASS native hosted SDK signature and runtime identity controls\n'
[ ! -s "$work/denied.log" ] || { cat "$work/denied.log" >&2; exit 1; }

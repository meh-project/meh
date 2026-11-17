#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: amd64_owned_recursion_test.sh COMPILER [STDLIB] [ordinary|ordinary-strings|ordinary-globals|ordinary-borrowed|ordinary-borrowed-large|ordinary-errors|ordinary-exports|ordinary-callables|ordinary-open-callables|ordinary-open-interfaces|ordinary-boxed|ordinary-buffers|ordinary-collections|ordinary-numeric|mixed|mixed-large]}
stdlib=${2:-$root/stdlib}
variant=${3:-ordinary}
open_calls=0; case "$variant" in ordinary-open-callables|ordinary-open-interfaces) open_calls=1;; esac
runtime_provider=0; case "$variant" in ordinary-boxed|ordinary-buffers|ordinary-collections|ordinary-numeric) runtime_provider=1;; esac
borrowed=0; case "$variant" in ordinary-borrowed|ordinary-borrowed-large) borrowed=1;; esac
case "$variant" in ordinary|ordinary-strings|ordinary-globals|ordinary-borrowed|ordinary-borrowed-large|ordinary-errors|ordinary-exports|ordinary-callables|ordinary-open-callables|ordinary-open-interfaces|ordinary-boxed|ordinary-buffers|ordinary-collections|ordinary-numeric|mixed|mixed-large) ;; *) printf 'Unknown owned recursion variant: %s\n' "$variant" >&2; exit 2;; esac
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
work=$(mktemp -d "${TMPDIR:-/tmp}/meh-amd64-owned-recursion.XXXXXX")
cleanup() {
 rc=$?
 if [ "$rc" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$work";
 else printf 'Owned recursion artefacts: %s\n' "$work" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
run() { if ! "$@" > "$work/command.log" 2>&1; then cat "$work/command.log" >&2; exit 1; fi; }
driver() {
 if [ -n "${AMD64_RAW_RUNNER:-}" ]; then "$AMD64_RAW_RUNNER" "$1" "$2";
 else "${CC:-cc}" -std=c11 -O2 -Wall -Wextra -Werror -pthread "$2" "$1" -o "$work/check" && "$work/check"; fi
}
collection_nil_control() {
 if [ "$variant" != ordinary-collections ]; then return; fi
 printf '#define OWNED_COLLECTION_NIL_CONTROL 1\n' > "$work/nil.c"; cat "$2" >> "$work/nil.c"
 rc=0; driver "$1" "$work/nil.c" > "$work/nil.log" 2>&1 || rc=$?
 if [ "$rc" != 134 ] || ! grep -F 'map write' "$work/nil.log" > /dev/null || grep -F 'nil map returned' "$work/nil.log" > /dev/null; then cat "$work/nil.log"; exit 1; fi
}
source_diagnostics() {
 if [ "$variant" != ordinary-numeric ]; then return; fi
 moves='0 1'; if [ "$3" = llvm ]; then moves=0; fi
 for kind in 0 1; do
  message='integer division by zero'; source_line=$(awk '/ret 17\/kind/ {print NR}' "$work/main.meh")
  if [ "$kind" = 1 ]; then message='nil dereference'; source_line=$(awk '/ret value.value$/ {line=NR} END {print line}' "$work/main.meh"); fi
  for moving in $moves; do for c_path in 0 1 2; do
   if [ "$kind" = 1 ] && [ "$c_path" = 2 ]; then continue; fi
   printf '#define OWNED_DIAGNOSTIC_KIND %s\n' "$kind" > "$work/diagnostic.c"
   if [ "$moving" = 1 ]; then printf '#define OWNED_DIAGNOSTIC_MOVING 1\n' >> "$work/diagnostic.c"; fi
   path="$work/main.meh:$source_line"
   if [ "$c_path" = 1 ]; then printf '#define OWNED_DIAGNOSTIC_C_PATH 1\n' >> "$work/diagnostic.c"; path='caller-frame.meh:73'; fi
   if [ "$c_path" = 2 ]; then
    printf '#define OWNED_DIAGNOSTIC_C_PATH 1\n#define OWNED_DIAGNOSTIC_SCALAR 1\n' >> "$work/diagnostic.c"
    path="$work/scalar.meh:3"
   fi
   cat "$2" >> "$work/diagnostic.c"
   rc=0; driver "$1" "$work/diagnostic.c" > "$work/diagnostic.log" 2>&1 || rc=$?
   if [ "$rc" != 134 ] || ! grep -F "runtime: $message at $path" "$work/diagnostic.log" > /dev/null || ! grep -F 'runtime: backtrace:' "$work/diagnostic.log" > /dev/null; then cat "$work/diagnostic.log"; exit 1; fi
   frame=0
   if [ "$moving" = 1 ]; then frame=5; if [ "$c_path" != 0 ]; then frame=3; fi; fi
   if ! grep -F "  #$frame at " "$work/diagnostic.log" > /dev/null; then cat "$work/diagnostic.log"; printf 'Incomplete diagnostic backtrace\n' >&2; exit 1; fi
   printf 'PASS source diagnostic: %s kind=%s moving=%s C-path=%s\n' "$3" "$kind" "$moving" "$c_path"
  done; done
 done
 if [ "$3" = native ]; then
  printf '#define OWNED_DIAGNOSTIC_KIND 0\n#define OWNED_DIAGNOSTIC_MOVING 1\n#define OWNED_DIAGNOSTIC_C_PATH 1\n#define OWNED_DIAGNOSTIC_SCALAR 1\n#define OWNED_DIAGNOSTIC_SCALAR_POSITIVE 1\n' > "$work/diagnostic.c"
  cat "$2" >> "$work/diagnostic.c"
  run driver "$1" "$work/diagnostic.c"
  grep -F 'scalar arguments survive stack growth' "$work/command.log" > /dev/null || { cat "$work/command.log"; exit 1; }
  printf 'PASS large scalar frame arguments across stack growth\n'
 fi
}
reference_compiler() {
 if [ -x "$work/reference" ]; then return; fi
 if [ -n "${AMD64_REFERENCE_COMPILER:-}" ]; then cp "$AMD64_REFERENCE_COMPILER" "$work/reference"; return; fi
 mkdir "$work/reference-project"
 cp "$root"/mehc/*.meh "$work/reference-project/"
 cp -R "$root/mehc/compiler" "$root/mehc/script" "$root/mehc/asm" "$work/reference-project/"
 cp "$root/tests/toolchain/fixtures/amd64_strings/reference.meh" "$work/reference-project/main.meh"
 : > "$work/reference-project/mehkfile"
 run "$compiler" build "$work/reference-project/main.meh" --stdlib "$stdlib" --static-runtime --static-stdlib --force -o "$work/reference"
}
fixture="$root/tests/toolchain/fixtures/morestack_migration"
base_variant=$variant; case "$variant" in ordinary-strings|ordinary-globals|ordinary-borrowed|ordinary-borrowed-large|ordinary-errors|ordinary-exports|ordinary-callables|ordinary-open-callables|ordinary-open-interfaces|ordinary-boxed|ordinary-buffers|ordinary-collections|ordinary-numeric) base_variant=ordinary;; esac
: > "$work/mehkfile"
cat "$fixture/recursive.meh" "$fixture/owned.meh" > "$work/main.meh"
if [ "$variant" = ordinary-globals ]; then
 run ruby -e 'p=ARGV[0]; s=File.read(p); abort "missing owned recursion" unless s.sub!(/^fn ownedRecur\(.*?^}/m,File.read(ARGV[1])); File.write(p,s)' "$work/main.meh" "$fixture/owned_globals.meh"
fi
if [ "$borrowed" = 1 ]; then
 run ruby -e 'p=ARGV[0]; s=File.read(p); replacement="if n<=0 { aliases=[value,value]; text=\"borrow\"; words=[text,text]; if borrowedOwnedRound(384,value,aliases,text,words,ownedBait,uint64(19))!=385 { ownedMismatch+=1 }; ret 1 }"; abort "missing owned recursive base" unless s.sub!("if n<=0 { ret 1 }",replacement); File.write(p,s+"\n"+File.read(ARGV[1]))' "$work/main.meh" "$fixture/borrowed_owned.meh"
fi
if [ "$runtime_provider" = 1 ]; then
 export MEH_AMD64_CALLABLE_ABI=checked
fi
if [ "$variant" = ordinary-boxed ]; then
 run ruby -e 'p=ARGV[0]; s=File.read(p); abort "missing string recursion" unless s.sub!(/^fn ownedParameterString\(.*?^}/m,File.read(ARGV[1])); File.write(p,s)' "$work/main.meh" "$fixture/owned_boxed.meh"
fi
if [ "$variant" = ordinary-strings ]; then
 run ruby -e 'p=ARGV[0]; s=File.read(p); abort "missing string recursion" unless s.sub!(/^fn ownedParameterString\(.*?^}/m,File.read(ARGV[1])); File.write(p,s)' "$work/main.meh" "$fixture/owned_strings.meh"
fi
if [ "$variant" = ordinary-numeric ]; then
 run ruby -e 'p=ARGV[0]; s=File.read(p); abort "missing string recursion" unless s.sub!(/^fn ownedParameterString\(.*?^}/m,File.read(ARGV[1])); File.write(p,s)' "$work/main.meh" "$fixture/owned_numeric.meh"
 run ruby -e 'p=ARGV[0]; s=File.read(p); abort "missing owned reset" unless s.sub!("ownedBait=bait","ownedBait=bait; if mode==27 or mode==28 { ret uint64(numericDiagnostic(n,mode-27)) }"); File.write(p,s)' "$work/main.meh"
fi
if [ "$variant" = ordinary-buffers ]; then
 run ruby -e 'p=ARGV[0]; s=File.read(p); abort "missing string recursion" unless s.sub!(/^fn ownedParameterString\(.*?^}/m,File.read(ARGV[1])); File.write(p,s)' "$work/main.meh" "$fixture/owned_buffers.meh"
fi
if [ "$variant" = ordinary-collections ]; then
 run ruby -e 'p=ARGV[0]; s=File.read(p); abort "missing string recursion" unless s.sub!(/^fn ownedParameterString\(.*?^}/m,File.read(ARGV[1])); File.write(p,s)' "$work/main.meh" "$fixture/owned_collections.meh"
fi
if [ "$variant" = ordinary-borrowed-large ]; then run ruby "$fixture/large_borrowed_source.rb" "$work/main.meh"; fi
if [ "$variant" = ordinary-errors ]; then
 run ruby -e 'p=ARGV[0]; s=File.read(p); abort "missing string recursion" unless s.sub!(/^fn ownedParameterString\(.*?^}/m,File.read(ARGV[1])); File.write(p,s)' "$work/main.meh" "$fixture/owned_errors.meh"
fi
if [ "$variant" = ordinary-callables ] || [ "$open_calls" = 1 ]; then
 run ruby -e 'p=ARGV[0]; s=File.read(p); abort "missing string recursion" unless s.sub!(/^fn ownedParameterString\(.*?^}/m,File.read(ARGV[1])); File.write(p,s)' "$work/main.meh" "$fixture/owned_callables.meh"
fi
if [ "$open_calls" = 1 ]; then
 export MEH_AMD64_CALLABLE_ABI=checked
 mkdir "$work/makers" "$work/readers"
 kind=callable; reader_symbol=ReadFn
 if [ "$variant" = ordinary-open-interfaces ]; then
  kind=interface; reader_symbol=ReadView; mkdir "$work/views"
  cp "$fixture/open_interface_view.meh" "$work/views/main.meh"
 fi
 cp "$fixture/open_${kind}_reader.meh" "$work/readers/main.meh"
 printf '\nfn ResetOpen() { ownedDeaths=0; ownedHash=0; ownedMismatch=0 }\n' >> "$work/main.meh"
 # Make the independently compiled callback exceed the bounded entry margin.
 run ruby -e 's=File.read(ARGV[0]); body=(0...96).map { |i| "slot#{i}:int64=#{i}" }.join("; "); sum=(0...96).map { |i| "slot#{i}" }.join("+"); abort "missing callback" unless s.sub!(/ret (?:self\.)?value/) { |result| body+"; if #{sum}!=4560 { ret \"\" }; "+result }; File.write(ARGV[1],s)' "$fixture/open_${kind}_maker.meh" "$work/makers/main.meh"
fi
if [ "$variant" = ordinary-exports ]; then cat "$fixture/exports.meh" >> "$work/main.meh"; fi

if [ "$base_variant" != ordinary ]; then
 cat "$fixture/mixed_owned.meh" >> "$work/main.meh"
 run ruby -e 'p=ARGV[0]; s=File.read(p); marker="ownedDeaths=0; ownedHash=0; ownedMismatch=0; ownedBait=bait"; abort "missing owned entry reset" unless s.sub!(marker,marker+"\n if mode==26 { ret runNumericTuple(n,bait) }; if mode==24 { ret runMixedTupleOwned(n,bait,move(text)) }; if mode==25 { ret runMixedNumeric(n,bait) }; if mode>=19 { ret runMixedOwned(n,bait,mode,move(text)) }"); File.write(p,s)' "$work/main.meh"
 if [ "$variant" = mixed-large ]; then run ruby "$fixture/large_mixed_source.rb" "$work/main.meh" "$work/large-main.meh"; mv "$work/large-main.meh" "$work/main.meh"; fi
 cp -R "$stdlib" "$work/stdlib"
 rm -rf "$work/stdlib/runtime"; mkdir "$work/stdlib/runtime"
 cp "$fixture/mixed_runtime.meh" "$work/stdlib/runtime/runtime.meh"
fi
if [ "$variant" = ordinary-numeric ]; then
 run ruby -e 'locals=(0...96).map { |i| "slot#{i}:int64=#{i}" }.join("; "); sum=(0...96).map { |i| "slot#{i}" }.join("+"); File.write(ARGV[0],"fn Divide(n:int64,divisor:int64) int64\n{ #{locals}; if #{sum}!=4560 { ret -1 }; if n>0 { ret Divide(n-1,divisor)+1 }\nret 17/divisor\n}\n")' "$work/scalar.meh"
fi
run ruby "$fixture/native_roots.rb" "$stdlib" "$work"
mkdir "$work/deny"
cat > "$work/deny/blocked" <<'BLOCK'
#!/bin/sh
printf '%s\n' "$0" >> "$MEH_DENIED_TOOL_LOG"
exit 97
BLOCK
chmod +x "$work/deny/blocked"
for tool in opt llc llvm-as llvm-link clang clang++ ld ld.lld; do ln -s blocked "$work/deny/$tool"; done
export MEH_CACHE_DIR="$work/cache" MEH_DENIED_TOOL_LOG="$work/denied.log"
native_command() {
 env PATH="$work/deny:$PATH" MEH_BACKEND=amd64-native MEH_BACKEND_OBJECT_ONLY=1 MEH_AMD64_PIPELINE="$pipeline" \
  "$compiler" build "$1" --stdlib "$native_stdlib" --target linux/amd64 --runtime full --force -o "$2"
}
native() { run native_command "$@"; }
native_provider() {
 env PATH="$work/deny:$PATH" MEH_BACKEND=amd64-native MEH_BACKEND_OBJECT_ONLY=1 MEH_AMD64_PIPELINE="$pipeline" "$work/reference" "$work/provider-wrapper/main.meh" "$work/provider-stdlib" "$1" meh_runtime native-runtime
}
native_stdlib="$stdlib"; if [ "$base_variant" != ordinary ]; then native_stdlib="$work/stdlib"; fi
diagnostic_modes='false true'
if [ "$runtime_provider" = 1 ]; then
 # Hosted runtime objects currently use the full diagnostic cohort.
 diagnostic_modes=true
 cp -R "$stdlib" "$work/provider-stdlib"; rm -rf "$work/provider-stdlib/runtime"
 mkdir "$work/provider-wrapper"; printf '@mod runtime\n@inc runtime\n' > "$work/provider-wrapper/main.meh"
 reference_compiler
fi
for diagnostics in $diagnostic_modes; do
 extension=""; case "$variant" in ordinary-strings) extension=strings;; ordinary-globals) extension=concat;; ordinary-boxed) extension=boxed;; ordinary-buffers) extension=buffers;; ordinary-collections) extension=collections;; ordinary-numeric) extension=numeric;; esac
 run ruby "$fixture/native_owned.rb" "$stdlib" "$work" "$diagnostics" "$extension"
 if [ "$variant" = ordinary-exports ]; then
  run ruby -e 'p=ARGV[0]; s=File.read(p); abort "missing root pop bridge" unless s.sub!(" jmp rootabi.RootPop", " pxor %xmm1,%xmm1\n jmp rootabi.RootPop"); File.write(p,s)' "$work/bridges.s"
 fi
 printf '#define OWNED_ROOT_CONTROL 1\n' > "$work/driver.c"
 if [ "$runtime_provider" = 1 ]; then printf '#define OWNED_NATIVE_PROVIDER 1\n' >> "$work/driver.c"; fi
 if [ "$variant" = ordinary-collections ]; then printf '#define OWNED_COLLECTION_CONTROL 1\n#define OWNED_ANY_CONTROL 1\n' >> "$work/driver.c"; fi
 if [ "$variant" = ordinary-strings ]; then printf '#define OWNED_STRING_CONTROL 1\n' >> "$work/driver.c"; fi
 if [ "$variant" = ordinary-buffers ]; then printf '#define OWNED_BUFFER_CONTROL 1\n' >> "$work/driver.c"; fi
 if [ "$variant" = ordinary-boxed ]; then printf '#define OWNED_ANY_CONTROL 1\n' >> "$work/driver.c"; fi
 if [ "$variant" = ordinary-borrowed-large ]; then printf '#define OWNED_BORROW_DEPTH 16\n' >> "$work/driver.c"; fi
 if [ "$variant" = ordinary-globals ]; then printf '#define OWNED_GLOBAL_CONTROL 1\n' >> "$work/driver.c"; fi
 if [ "$variant" = ordinary-exports ]; then printf '#define OWNED_EXPORT_CONTROL 1\n' >> "$work/driver.c"; fi
 if [ "$variant" = ordinary-callables ] || [ "$open_calls" = 1 ]; then printf '#define OWNED_CALLABLE_CONTROL 1\n' >> "$work/driver.c"; fi
 if [ "$variant" = ordinary-open-interfaces ]; then printf '#define OWNED_OPEN_INTERFACE_CONTROL 1\n' >> "$work/driver.c"; fi
 if [ "$open_calls" = 1 ]; then printf '#define OWNED_OPEN_CALLABLE_CONTROL 1\n' >> "$work/driver.c"; fi
 if [ "$borrowed" = 1 ]; then printf '#define OWNED_BORROW_CONTROL 1\n' >> "$work/driver.c"; fi
 if [ "$base_variant" != ordinary ]; then printf '#define OWNED_MIXED_CONTROL 1\n' >> "$work/driver.c"; fi
 if [ "$variant" = ordinary-numeric ]; then printf '#define OWNED_NUMERIC_CONTROL 1\n#define OWNED_STRING_CONTROL 1\n#define OWNED_SOURCE_DIAGNOSTICS 1\n#define STACK_BOUNDS_CHANGED owned_diagnostic_bounds\n' >> "$work/driver.c"; fi
 cat "$work/owned-layout.h" >> "$work/driver.c"
 printf '#ifdef OWNED_SOURCE_DIAGNOSTICS\nstatic void owned_diagnostic_bounds(void);\n#ifdef OWNED_DIAGNOSTIC_KIND\nstatic void source_diagnostic_control(void);\n#endif\n#endif\nstatic void owned_controls(void);\n' >> "$work/driver.c"
 sed '/^int main(void) {/a\
 owned_controls();' "$fixture/recursive_policy.c" >> "$work/driver.c"
 cat "$fixture/owned_policy.inc" "$fixture/diagnostic_policy.inc" >> "$work/driver.c"
 if [ "$open_calls" = 1 ]; then cat "$fixture/open_callable_policy.inc" >> "$work/driver.c"; fi
 if [ "$variant" = ordinary-numeric ]; then cat "$fixture/diagnostic_probe.s" > "$work/diagnostic.s"; else : > "$work/diagnostic.s"; fi
 cat "$work/diagnostic.s" "$fixture/recursive_probe.s" "$fixture/owned_probe.s" > "$work/base.s"
 if [ "$open_calls" = 1 ]; then sed "s/readers.ReadFn/readers.$reader_symbol/g" "$fixture/open_callable_probe.s" >> "$work/base.s"; fi
 if [ "$variant" = ordinary-exports ]; then cat "$fixture/exports_probe.s" >> "$work/base.s"; fi
 if [ "$borrowed" = 1 ]; then cat "$fixture/borrowed_probe.s" >> "$work/base.s"; fi
 awk '$0=="meh_morestack:" { found=1; print ".text\n.globl meh_morestack" } found && /^.globl / { exit } found { print } END {if(!found) exit 1}' "$stdlib/runtime/asm/context_linux_x86_64.s" >> "$work/base.s"
 for symbol in meh_current_fp meh_relocate_address; do
  awk -v symbol="$symbol" '$0==symbol ":" { found=1; print ".text\n.globl " symbol } found && /^.globl / { exit } found { print } END {if(!found) exit 1}' "$stdlib/runtime/asm/context_linux_x86_64.s" >> "$work/base.s"
 done
 cat "$stdlib/runtime/asm/callback_address_linux_x86_64.s" >> "$work/base.s"
 if [ "$variant" = ordinary-collections ] || [ "$variant" = ordinary-numeric ]; then cat "$stdlib/runtime/asm/syscall_linux_x86_64.s" >> "$work/base.s"; fi
 printf '\n.section .note.GNU-stack,"",@progbits\n' >> "$work/base.s"
 bridges="$work/bridges.s"; if [ "$runtime_provider" = 1 ]; then bridges="$work/native-bridges.s"; fi
 cat "$work/base.s" "$bridges" > "$work/support.s"
 run "${AMD64_RAW_CLANG:-clang}" --target=x86_64-unknown-linux-gnu -c "$work/support.s" -o "$work/support.o"
 pipeline=legacy; native "$work/rootabi/main.meh" "$work/rootabi.o"
 for pipeline in legacy local registers; do
  if [ "$variant" = ordinary-collections ]; then
   native "$fixture/scalar_collections.meh" "$work/scalar-collections.o"
   run ruby -e 's=File.binread(ARGV[0]); %w[meh_morestack mehfn.MehRuntimeAmd64CallbackFrames].each { |name| abort "missing scalar collection frame check: #{name}" unless s.include?(name+"\0") }' "$work/scalar-collections.o"
  fi
  scalar_object=""; if [ "$variant" = ordinary-numeric ]; then native "$work/scalar.meh" "$work/scalar_diagnostics.o"; scalar_object="$work/scalar_diagnostics.o"; fi
  native "$work/main.meh" "$work/recursion.o"
  if [ "$runtime_provider" = 1 ]; then
   run native_provider "$work/provider.o"
  else native "$work/provider/main.meh" "$work/provider.o"; fi
  set --; if [ -n "$scalar_object" ]; then set -- "$scalar_object"; fi
  if [ "$open_calls" = 1 ]; then
   native "$work/makers/main.meh" "$work/makers.o"; native "$work/readers/main.meh" "$work/readers.o"
   set -- "$@" "$work/makers.o" "$work/readers.o"
  fi
  run "${AMD64_FREESTANDING_LD:-ld.lld}" -r "$work/recursion.o" "$work/provider.o" "$work/rootabi.o" "$work/support.o" "$@" -o "$work/combined.o"
  run driver "$work/combined.o" "$work/driver.c"
  collection_nil_control "$work/combined.o" "$work/driver.c"
  source_diagnostics "$work/combined.o" "$work/driver.c" native
  printf 'PASS owned recursion: %s diagnostics=%s variant=%s\n' "$pipeline" "$diagnostics" "$variant"
  if [ "$variant" = ordinary-buffers ]; then
   # Buffer transport also works under the unchanged default callable policy.
   (export MEH_AMD64_CALLABLE_ABI=closed; native "$work/main.meh" "$work/recursion.o")
   run "${AMD64_FREESTANDING_LD:-ld.lld}" -r "$work/recursion.o" "$work/provider.o" "$work/rootabi.o" "$work/support.o" -o "$work/combined.o"
   run driver "$work/combined.o" "$work/driver.c"
   printf 'PASS closed-policy buffer recursion: %s\n' "$pipeline"
  fi
 done
 if [ "$variant" = ordinary-collections ]; then
  printf 'preserve output\n' > "$work/closed-collections.o"; cp "$work/closed-collections.o" "$work/expected-closed.o"
  if (export MEH_AMD64_CALLABLE_ABI=closed; native_command "$fixture/scalar_collections.meh" "$work/closed-collections.o") > "$work/closed-collections.log" 2>&1; then printf 'Closed collection recursion was accepted\n' >&2; exit 1; fi
  grep -F 'recursive calls require runtime stack growth' "$work/closed-collections.log" > /dev/null || { cat "$work/closed-collections.log"; exit 1; }
  cmp "$work/expected-closed.o" "$work/closed-collections.o"
  printf 'PASS scalar collection frame admission and closed-policy output preservation\n'
 fi
 if [ "$variant" = ordinary-numeric ]; then
  printf 'preserve output\n' > "$work/rejected.o"; cp "$work/rejected.o" "$work/expected.o"
  if (export MEH_AMD64_CALLABLE_ABI=closed; native_command "$work/main.meh" "$work/rejected.o") > "$work/rejected.log" 2>&1; then printf 'Closed numeric recursion was accepted\n' >&2; exit 1; fi
  grep -F 'recursive calls require runtime stack growth' "$work/rejected.log" > /dev/null || { cat "$work/rejected.log"; exit 1; }
  cmp "$work/expected.o" "$work/rejected.o"
  cp "$work/provider-stdlib/runtime/runtime.meh" "$work/numeric-original.meh"
  run ruby -e 'p=ARGV[0]; s=File.read(p); abort "missing floating formatter" unless s.sub!("fn fmtFloatString(value:float64)","fn fmtFloatString(value:float32)"); File.write(p,s)' "$work/provider-stdlib/runtime/runtime.meh"
  if native_provider "$work/rejected.o" > "$work/rejected.log" 2>&1; then printf 'Incompatible numeric prototype was accepted\n' >&2; exit 1; fi
  grep -F 'numeric runtime entry requires its ordinary scalar-to-string signature' "$work/rejected.log" > /dev/null || { cat "$work/rejected.log"; exit 1; }
  cmp "$work/expected.o" "$work/rejected.o"
  mv "$work/numeric-original.meh" "$work/provider-stdlib/runtime/runtime.meh"
  for name in divZero nilDeref; do
   cp "$work/provider-stdlib/runtime/runtime.meh" "$work/diagnostic-original.meh"
   run ruby -e 'p,name=ARGV; s=File.read(p); abort "missing source diagnostic" unless s.sub!("fn #{name}(file:uint64, line:int64)","fn #{name}(file:uint64, line:int32)"); File.write(p,s)' "$work/provider-stdlib/runtime/runtime.meh" "$name"
   if native_provider "$work/rejected.o" > "$work/rejected.log" 2>&1; then printf 'Incompatible diagnostic prototype was accepted\n' >&2; exit 1; fi
   grep -F 'diagnostic runtime entry requires its ordinary source-location signature' "$work/rejected.log" > /dev/null || { cat "$work/rejected.log"; exit 1; }
   cmp "$work/expected.o" "$work/rejected.o"
   mv "$work/diagnostic-original.meh" "$work/provider-stdlib/runtime/runtime.meh"
  done
  printf 'PASS numeric policy, prototype and output-preservation controls\n'
 fi
 if [ "$runtime_provider" = 1 ]; then
  # A checked SDK must reject an unproved dependency, preserving old output.
  cp "$work/provider-stdlib/runtime/runtime.meh" "$work/provider-original.meh"
  run ruby -e 'p=ARGV[0]; s=File.read(p); abort "missing telemetry setup" unless s.sub!("memoryStatsData=storage; memoryStatsEnabled=true","memoryStatsData=storage; memoryStatsEnabled=true; BoxForeign()"); File.write(p,s+"\nextern fn BoxForeign()\n")' "$work/provider-stdlib/runtime/runtime.meh"
  printf 'preserve output\n' > "$work/rejected-provider.o"; cp "$work/rejected-provider.o" "$work/expected-provider.o"
  if native_provider "$work/rejected-provider.o" > "$work/rejected-provider.log" 2>&1; then printf 'Unproved checked runtime dependency was accepted\n' >&2; exit 1; fi
  grep -F 'checked runtime callbacks require supported frame contracts' "$work/rejected-provider.log" > /dev/null || { cat "$work/rejected-provider.log"; exit 1; }
  cmp "$work/expected-provider.o" "$work/rejected-provider.o"
  mv "$work/provider-original.meh" "$work/provider-stdlib/runtime/runtime.meh"
  printf 'PASS checked runtime dependency rejection and output preservation\n'
 fi
 # Missing and incompatible callback-frame providers must fail explicitly.
 # Only the completed final link or the execution trap counts, never a timeout.
 contracts='missing incompatible'; if [ "$variant" = ordinary-boxed ]; then contracts="$contracts untagged"; fi
 if [ "$variant" = ordinary-numeric ]; then contracts="$contracts fmtIntString fmtUintString fmtFloatString divZero nilDeref"; fi
 for contract in $contracts; do
  contract_option=""; if [ "$runtime_provider" = 1 ]; then contract_option=--wrap=mehfn.MehRuntimeAmd64CallbackFrames; fi
  if [ "$runtime_provider" = 1 ]; then
   cp "$bridges" "$work/contract.s"
   if [ "$contract" = incompatible ]; then printf '\n.text\n.globl __wrap_mehfn.MehRuntimeAmd64CallbackFrames\n__wrap_mehfn.MehRuntimeAmd64CallbackFrames:\n xor %%eax,%%eax\n ret\n' >> "$work/contract.s"; fi
   case "$contract" in fmtIntString|fmtUintString|fmtFloatString|divZero|nilDeref)
    contract_option="--wrap=mehfn.$contract"
    printf '\n.text\n.globl __wrap_mehfn.%s\n__wrap_mehfn.%s:\n jmp __real_mehfn.%s\n' "$contract" "$contract" "$contract" >> "$work/contract.s";; esac
   if [ "$contract" = untagged ]; then
    contract_option=--wrap=mehfn.anyBoxRelease
    printf '\n.text\n.globl __wrap_mehfn.anyBoxRelease\n__wrap_mehfn.anyBoxRelease:\n jmp __real_mehfn.anyBoxRelease\n' >> "$work/contract.s"
   fi
  elif [ "$contract" = missing ]; then
   sed '/^ jmp provider.MehRuntimeAmd64CallbackFrames$/d; /^.globl mehfn.MehRuntimeAmd64CallbackFrames$/d; /^mehfn.MehRuntimeAmd64CallbackFrames:$/d' "$work/bridges.s" > "$work/contract.s"
  else
   sed 's/^ jmp provider.MehRuntimeAmd64CallbackFrames$/ xor %eax,%eax; ret/' "$work/bridges.s" > "$work/contract.s"
  fi
  cat "$work/base.s" >> "$work/contract.s"
  run "${AMD64_RAW_CLANG:-clang}" --target=x86_64-unknown-linux-gnu -c "$work/contract.s" -o "$work/contract-support.o"
  run "${AMD64_FREESTANDING_LD:-ld.lld}" -r $contract_option "$work/recursion.o" "$work/provider.o" "$work/rootabi.o" "$work/contract-support.o" "$@" -o "$work/contract.o"
  rc=0
  contract_driver="$work/driver.c"
  case "$contract" in divZero|nilDeref)
   kind=0; if [ "$contract" = nilDeref ]; then kind=1; fi
   printf '#define OWNED_DIAGNOSTIC_KIND %s\n#define OWNED_DIAGNOSTIC_MOVING 1\n' "$kind" > "$work/contract-driver.c"
   cat "$work/driver.c" >> "$work/contract-driver.c"; contract_driver="$work/contract-driver.c";; esac
  driver "$work/contract.o" "$contract_driver" > "$work/contract.log" 2>&1 || rc=$?
  if [ "$contract" = missing ]; then
   [ "$rc" = 1 ] && grep -E 'undefined reference to|undefined symbol:' "$work/contract.log" > /dev/null && grep -F 'mehfn.MehRuntimeAmd64CallbackFrames' "$work/contract.log" > /dev/null || { cat "$work/contract.log"; exit 1; }
  else
   [ "$rc" = 132 ] || { cat "$work/contract.log"; printf 'Incompatible provider did not trap\n' >&2; exit 1; }
  fi
  printf 'PASS callback contract rejection: %s\n' "$contract"
 done
 if [ "$base_variant" != ordinary ]; then
  sed 's/^ jmp rootabi.RootPush$/ ret/' "$work/bridges.s" > "$work/no-roots.s"
  cat "$work/base.s" >> "$work/no-roots.s"
  run "${AMD64_RAW_CLANG:-clang}" --target=x86_64-unknown-linux-gnu -c "$work/no-roots.s" -o "$work/no-roots.o"
  run "${AMD64_FREESTANDING_LD:-ld.lld}" -r "$work/recursion.o" "$work/provider.o" "$work/rootabi.o" "$work/no-roots.o" -o "$work/no-roots-combined.o"
  rc=0; driver "$work/no-roots-combined.o" "$work/driver.c" > "$work/no-roots.log" 2>&1 || rc=$?
  [ "$rc" = 134 ] && grep -F 'owned recursion result, lifetime or cleanup registration' "$work/no-roots.log" > /dev/null || { cat "$work/no-roots.log"; printf 'Missing mixed roots were not detected\n' >&2; exit 1; }
 fi
 # The same source and C expectations serve as the ordinary LLVM ABI/lifetime oracle.
 if [ -n "${AMD64_RAW_OPT:-}" ] && [ -n "${AMD64_RAW_LLC:-}" ]; then
  reference_compiler
  reference_source="$work/main.meh"
  if [ "$base_variant" != ordinary ]; then
   run ruby -e 'source=File.read(ARGV[0]).sub("@inc runtime\n","").gsub("runtime.CurrentFrame()","mixedCurrentFrame()").gsub("runtime.SelectWord(","mixedSelectWord("); runtime=File.read(ARGV[1]).sub("@mod runtime\n","").gsub("CurrentFrame()","mixedCurrentFrame()").gsub("SelectWord(","mixedSelectWord("); File.write(ARGV[2],runtime+source)' "$work/main.meh" "$fixture/mixed_runtime.meh" "$work/reference-main.meh"
   reference_source="$work/reference-main.meh"
  fi
  run "$work/reference" "$reference_source" "$stdlib" "$work/reference.ll"
  run "$work/reference" "$work/provider/main.meh" "$stdlib" "$work/provider.ll" provider
  if [ "$open_calls" = 1 ]; then
   run "$work/reference" "$work/makers/main.meh" "$stdlib" "$work/makers.ll"
   run "$work/reference" "$work/readers/main.meh" "$stdlib" "$work/readers.ll"
  fi
  cat "$work/diagnostic.s" "$stdlib/runtime/asm/callback_address_linux_x86_64.s" "$work/bridges.s" > "$work/reference-support.s"
  if [ "$variant" = ordinary-collections ] || [ "$variant" = ordinary-numeric ]; then cat "$stdlib/runtime/asm/syscall_linux_x86_64.s" >> "$work/reference-support.s"; fi
  symbols=meh_relocate_address
  if [ "$base_variant" != ordinary ] || [ "$variant" = ordinary-numeric ]; then symbols="$symbols meh_current_fp"; fi
  for symbol in $symbols; do
   awk -v symbol="$symbol" '$0==symbol ":" { found=1; print ".text\n.globl " symbol } found && /^.globl / { exit } found { print } END {if(!found) exit 1}' "$stdlib/runtime/asm/context_linux_x86_64.s" >> "$work/reference-support.s"
  done
  run "${AMD64_RAW_CLANG:-clang}" --target=x86_64-unknown-linux-gnu -c "$work/reference-support.s" -o "$work/reference-support.o"
  printf '#define LLVM_CONTROL 1\n#define PREFIX "mehfn."\n' > "$work/reference.c"
  cat "$work/driver.c" >> "$work/reference.c"
  if [ "$variant" = ordinary-numeric ]; then run "$work/reference" "$work/scalar.meh" "$stdlib" "$work/scalar.ll"; fi
  parts='reference provider'; if [ "$variant" = ordinary-numeric ]; then parts="$parts scalar"; fi; if [ "$open_calls" = 1 ]; then parts="$parts makers readers"; fi
  for part in $parts; do
   roots=mehfn.Recur,mehfn.BitRecur,mehfn.MutualA,mehfn.RunOwned,mehfn.OwnedDeaths,mehfn.OwnedMismatch
   if [ "$variant" = ordinary-exports ] && [ "$part" = reference ]; then roots=$roots,mehfn.ExportPair,mehfn.ConsumeExportPair,mehfn.ExportWide,mehfn.ExportMemory,mehfn.ExportFloatPair,mehfn.CheckExportMemory; fi
   if [ "$borrowed" = 1 ] && [ "$part" = reference ]; then roots=$roots,mehfn.BorrowedOwnerAlias; fi
   if [ "$open_calls" = 1 ] && [ "$part" = reference ]; then roots=$roots,mehfn.ResetOpen; fi
   if [ "$part" = makers ]; then roots=mehfn.makers.MakeReader; fi
   if [ "$part" = readers ]; then roots=mehfn.readers.$reader_symbol; fi
   if [ "$part" = scalar ]; then roots=mehfn.Divide; fi
   if [ "$part" = provider ]; then roots=provider.MehRuntimeAmd64CallbackFrames,provider.Retain,provider.Release,provider.ClassAlloc,provider.ListNew,provider.ListGrow,provider.ListRetain,provider.ListRelease,provider.StrRetain,provider.StrRelease,provider.StrCmp,provider.StrConcat,provider.StrAppend,provider.StrPrepend,provider.StrSlice,provider.StrByte,provider.StrBytes,provider.StrFromBytes,provider.RuntimeSetArgs,provider.RuntimeStartupArgv,provider.ListTeardownFinish,provider.AnyBoxAlloc,provider.AnyBoxPayload,provider.AnyBoxRelease,provider.AnyBoxTeardownFinish,provider.BytesNew,provider.BytesGrow,provider.BytesAppend,provider.BytesRelease,provider.BufferNew,provider.BufferFree,provider.BufferReset,provider.BufferLen,provider.BufferCap,provider.BufferAppend,provider.BufferAppendByte,provider.BufferFreeze,provider.MapNew,provider.MapRetain,provider.MapRelease,provider.MapSet,provider.MapGet,provider.MapDelete,provider.MapLen,provider.MapIter,provider.MapTeardownFinish,provider.SetNew,provider.SetRetain,provider.SetRelease,provider.SetAdd,provider.SetHas,provider.SetDelete,provider.SetLen,provider.SetIter,provider.FmtIntString,provider.FmtUintString,provider.FmtFloatString,provider.NilDeref,provider.DivZero; fi
   run "$AMD64_RAW_OPT" --passes=internalize,globaldce,verify "--internalize-public-api-list=$roots" "$work/$part.ll" -o "$work/$part-base.bc"
  done
  for level in 0 2; do
   passes=verify; if [ "$level" = 2 ]; then passes='default<O2>,verify'; fi
   for part in $parts; do
    run "$AMD64_RAW_OPT" "--passes=$passes" "$work/$part-base.bc" -o "$work/$part.bc"
    run "$AMD64_RAW_LLC" -O"$level" -filetype=obj -relocation-model=pic "$work/$part.bc" -o "$work/$part-llvm.o"
   done
   set --; if [ "$open_calls" = 1 ]; then set -- "$work/makers-llvm.o" "$work/readers-llvm.o"; fi
   if [ "$variant" = ordinary-numeric ]; then set -- "$@" "$work/scalar-llvm.o"; fi
   run "${AMD64_FREESTANDING_LD:-ld.lld}" -r "$work/reference-llvm.o" "$work/provider-llvm.o" "$work/rootabi.o" "$work/reference-support.o" "$@" -o "$work/llvm.o"
   run driver "$work/llvm.o" "$work/reference.c"
   collection_nil_control "$work/llvm.o" "$work/reference.c"
   source_diagnostics "$work/llvm.o" "$work/reference.c" llvm
   printf 'PASS owned recursion: LLVM O%s diagnostics=%s variant=%s\n' "$level" "$diagnostics" "$variant"
   if [ "$variant" = ordinary-exports ]; then printf 'LLVM three-word results: source semantics checked; direct C sret ABI remains unsupported\n'; fi
  done
 fi
done
if [ "$open_calls" = 1 ]; then
 printf 'preserve output\n' > "$work/rejected.o"; cp "$work/rejected.o" "$work/expected.o"
 if (MEH_AMD64_CALLABLE_ABI=invalid native_command "$work/readers/main.meh" "$work/rejected.o") > "$work/rejected.log" 2>&1; then printf 'Unknown callable ABI was accepted\n' >&2; exit 1; fi
 grep -F 'unknown MEH_AMD64_CALLABLE_ABI' "$work/rejected.log" > /dev/null || { cat "$work/rejected.log"; exit 1; }
 cmp "$work/expected.o" "$work/rejected.o"
 while IFS='|' read -r source diagnostic; do
  printf '%s\n' "$source" > "$work/raw-callable.meh"
  rejection_abi=${MEH_AMD64_CALLABLE_ABI:-closed}; case "$source" in 'fn OpenBox'*) rejection_abi=closed;; esac
  if MEH_AMD64_CALLABLE_ABI="$rejection_abi" native_command "$work/raw-callable.meh" "$work/rejected.o" > "$work/rejected.log" 2>&1; then printf 'Raw-word callable transport was accepted\n' >&2; exit 1; fi
  grep -F "$diagnostic" "$work/rejected.log" > /dev/null || { cat "$work/rejected.log"; exit 1; }
  cmp "$work/expected.o" "$work/rejected.o"
 done <<'RAW_CALLABLES'
extern fn meh_current_fp() uint64 fn FrameMaker() fn() uint64 { ret fn() uint64 { ret meh_current_fp() } }|checked callable entries cannot transport raw-word address roles
extern fn meh_current_fp() uint64 fn FrameMaker() fn() uint64,int64 { ret fn() uint64,int64 { ret meh_current_fp(),7 } }|checked callable entries cannot transport raw-word address roles
extern fn meh_current_fp() uint64 @unsafe fn rawRead(address:uint64) int64 { ret rawLoad64(address,0) } @unsafe fn UseFrame() int64 { callback=rawRead; ret callback(meh_current_fp()) }|checked callable arguments cannot carry raw-word addresses
extern fn meh_current_fp() uint64 @unsafe fn rawRead(address:uint64) int64 { ret rawLoad64(address,0) } @unsafe fn UseFrame() int64 { callback=rawRead; address=meh_current_fp(); ret callback(address) }|checked callable arguments cannot carry raw-word addresses
extern fn meh_current_fp() uint64 @unsafe fn rawRead(address:uint64) int64,int64 { ret int64(rawLoad64(address,0)),7 } @unsafe fn UseFrame() int64 { callback=rawRead; first,second=callback(meh_current_fp()); ret first+second }|checked callable arguments cannot carry raw-word addresses
extern fn meh_current_fp() uint64 @unsafe fn rawRead(address:uint64) int64,int64 { ret int64(rawLoad64(address,0)),7 } @unsafe fn UseFrame() int64,int64 { callback=rawRead; ret callback(meh_current_fp()) }|checked callable arguments cannot carry raw-word addresses
extern fn meh_current_fp() uint64 interface RawView { fn read(address:uint64) int64 } @unsafe fn UseFrame(view:RawView) int64 { ret view.read(meh_current_fp()) }|checked callable arguments cannot carry raw-word addresses
extern fn meh_current_fp() uint64 interface RawView { fn read(address:uint64) int64,int64 } @unsafe fn UseFrame(view:RawView) int64 { first,second=view.read(meh_current_fp()); ret first+second }|checked callable arguments cannot carry raw-word addresses
extern fn meh_current_fp() uint64 interface RawView { fn read(address:uint64) int64,int64 } @unsafe fn UseFrame(view:RawView) int64,int64 { ret view.read(meh_current_fp()) }|checked callable arguments cannot carry raw-word addresses
extern fn meh_current_fp() uint64 interface RawView { fn read() uint64 } class RawReader { fn read() uint64 { ret meh_current_fp() } } fn MakeView() RawView { ret new RawReader }|checked callable entries cannot transport raw-word address roles
fn OpenBox(value:any,n:int64) int64 { if n>0 { ret OpenBox(value,n-1) }; ret 0 }|open callable frame boundary
RAW_CALLABLES
 printf 'PASS checked callable ABI and output-preserving configuration rejection\n'
fi
if [ "$variant" = ordinary-callables ]; then
 while IFS='|' read -r source diagnostic; do
  cat "$work/main.meh" > "$work/rejected.meh"; printf '\n%s\n' "$source" >> "$work/rejected.meh"
  printf 'preserve output\n' > "$work/rejected.o"; cp "$work/rejected.o" "$work/expected.o"
  if native_command "$work/rejected.meh" "$work/rejected.o" > "$work/rejected.log" 2>&1; then printf 'Unsupported callable frame was accepted\n' >&2; exit 1; fi
  grep -F "$diagnostic" "$work/rejected.log" > /dev/null || { cat "$work/rejected.log"; exit 1; }
  cmp "$work/expected.o" "$work/rejected.o"
 done <<'CASES'
fn unknownCallback(callback:fn(uint64,int64) uint64,n:int64) uint64 { if n>0 { ret unknownCallback(callback,n-1) }; ret callback(uint64(1),n) } fn UnknownCallback(n:int64) uint64 { ret unknownCallback(nil,n) }|indirect mixed callback
fn borrowedCallback(callback:borrow[fn() string],n:int64) string { if n>0 { ret borrowedCallback(callback,n-1) }; ret callback() } fn BorrowCallback(n:int64) string { callback=fn() string { ret "borrow" }; ret borrowedCallback(callback,n) }|unsupported mixed parameter
fn OpenCallback(callback:fn() string,n:int64) string { if n>0 { ret OpenCallback(callback,n-1) }; ret callback() }|open callable frame boundary
class OpenHolder { callback:fn() string } fn OpenCallback(value:OpenHolder,n:int64) string { if n>0 { ret OpenCallback(value,n-1) }; ret value.callback() }|open callable frame boundary
CASES
 printf 'PASS borrowed callable rejection control\n'
fi
if [ "$base_variant" != ordinary ]; then
 run ruby "$fixture/mixed_rejections.rb" "$work/main.meh" "$work/rejections"
 for rejected in large address indirect capture borrow; do
  printf 'preserve output\n' > "$work/rejected.o"; cp "$work/rejected.o" "$work/expected.o"
  rejection_abi=${MEH_AMD64_CALLABLE_ABI:-closed}
  # The opaque-dispatch rejection covers the closed policy.
  if [ "$rejected" = indirect ]; then rejection_abi=closed; fi
  if MEH_AMD64_CALLABLE_ABI="$rejection_abi" native_command "$work/rejections/$rejected.meh" "$work/rejected.o" > "$work/rejected.log" 2>&1; then printf 'Unsupported mixed frame was accepted: %s\n' "$rejected" >&2; exit 1; fi
  grep -Fq -f "$work/rejections/$rejected.error" "$work/rejected.log" || { cat "$work/rejected.log"; exit 1; }
  cmp "$work/expected.o" "$work/rejected.o"
 done
 printf 'PASS mixed recursion rejection and output-preservation controls\n'
fi
[ ! -s "$work/denied.log" ] || { cat "$work/denied.log" >&2; exit 1; }

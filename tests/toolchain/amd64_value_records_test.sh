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
mkdir "$work/project" "$work/programme" "$work/reject" "$work/deny" "$work/foreign"
cp "$fixture/main.meh" "$work/project/"
cp "$fixture/foreign.meh" "$work/foreign/main.meh"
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
 if [ -n "${AMD64_RAW_RUNNER:-}" ]; then run "$AMD64_RAW_RUNNER" "$1" "$2"
 else run "${CC:-cc}" -std=c11 -O2 -Wall -Wextra -Werror "$2" "$1" -o "$work/check"; run "$work/check"; fi
}
for pipeline in legacy local registers; do
 run env PATH="$work/deny:$PATH" MEH_BACKEND=amd64-native MEH_BACKEND_OBJECT_ONLY=1 MEH_AMD64_PIPELINE="$pipeline" "$compiler" build "$work/project/main.meh" --stdlib "$stdlib" --target linux/amd64 --runtime minimal --force -o "$work/values.o"
 driver "$work/values.o" "$fixture/driver.c"
 run env PATH="$work/deny:$PATH" MEH_BACKEND=amd64-native MEH_BACKEND_OBJECT_ONLY=1 MEH_AMD64_PIPELINE="$pipeline" "$compiler" build "$work/foreign/main.meh" --stdlib "$stdlib" --target linux/amd64 --runtime minimal --force -o "$work/foreign.o"
 driver "$work/foreign.o" "$fixture/foreign.c"
run env PATH="$work/deny:$PATH" MEH_BACKEND=amd64-native MEH_AMD64_PIPELINE="$pipeline" CC="${AMD64_FREESTANDING_CC:-/usr/bin/clang}" "$compiler" build "$work/programme/main.meh" --stdlib "$stdlib" --target linux/amd64 --runtime minimal --linker "$linker" --linker-script "$work/heap.ld" --force -o "$work/programme-image"
if [ -n "${AMD64_EXECUTABLE_RUNNER:-}" ]; then run "$AMD64_EXECUTABLE_RUNNER" "$work/programme-image"; else run "$work/programme-image"; fi
 for rejection in export nested free; do
  case "$rejection" in
   export) body='fn Export(p:Point) uint64 { ret p.value }'; message='minimal record exports require their C by-value bridge';;
   nested) body='struct Outer { point:Point }
fn Run() uint64 { p=new Outer; ret p.point.value }'; message='minimal record fields require scalar values';;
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
if [ -n "${AMD64_RAW_OPT:-}" ] && [ -n "${AMD64_RAW_LLC:-}" ]; then
 run env MEH_BACKEND=llvm "$compiler" emit-ir "$work/project/main.meh" --stdlib "$stdlib" --target linux/amd64 --freestanding --runtime minimal --force -o "$work/reference.ll"
 printf '#define VALUE_PREFIX "mehfn."\n' > "$work/reference.c"; cat "$fixture/driver.c" >> "$work/reference.c"
 run env MEH_BACKEND=llvm "$compiler" emit-ir "$work/foreign/main.meh" --stdlib "$stdlib" --target linux/amd64 --freestanding --runtime minimal --force -o "$work/foreign.ll"
 printf '#define VALUE_PREFIX "mehfn."\n' > "$work/foreign-reference.c"; cat "$fixture/foreign.c" >> "$work/foreign-reference.c"
 for optimisation in O0 O2; do
  passes=verify; if [ "$optimisation" = O2 ]; then passes='default<O2>'; fi
  run "$AMD64_RAW_OPT" "--passes=$passes" "$work/reference.ll" -o "$work/reference.bc"
  run "$AMD64_RAW_LLC" "-$optimisation" -filetype=obj -relocation-model=pic "$work/reference.bc" -o "$work/reference.o"
  driver "$work/reference.o" "$work/reference.c"
  run "$AMD64_RAW_OPT" "--passes=$passes" "$work/foreign.ll" -o "$work/foreign.bc"
  run "$AMD64_RAW_LLC" "-$optimisation" -filetype=obj -relocation-model=pic "$work/foreign.bc" -o "$work/foreign-reference.o"
  driver "$work/foreign-reference.o" "$work/foreign-reference.c"
 done
fi
printf 'Native amd64 value records: layout, frame/heap storage, copies, private/C calls, ownership and rejection controls pass\n'

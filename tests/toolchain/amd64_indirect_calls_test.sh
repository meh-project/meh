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
 if [ -n "${AMD64_RAW_RUNNER:-}" ]; then run "$AMD64_RAW_RUNNER" "$work/combined.o" "$fixture/driver.c"
 else run "${CC:-cc}" -std=c11 -O2 -Wall -Wextra -Werror "$fixture/driver.c" "$work/combined.o" -o "$work/driver"; run "$work/driver"; fi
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
if [ -n "${AMD64_RAW_OPT:-}" ] && [ -n "${AMD64_RAW_LLC:-}" ]; then
 for mode in basic minimal; do
  run env MEH_BACKEND=llvm "$compiler" emit-ir "$work/project/main.meh" --stdlib "$stdlib" --freestanding --runtime "$mode" --target linux/amd64 --force -o "$work/reference.ll"
  for optimisation in O0 O2; do
   passes=verify; if [ "$optimisation" = O2 ]; then passes='default<O2>'; fi
   run "$AMD64_RAW_OPT" "--passes=$passes" "$work/reference.ll" -o "$work/reference.bc"
   run "$AMD64_RAW_LLC" "-$optimisation" -filetype=obj -relocation-model=pic "$work/reference.bc" -o "$work/reference.o"
   driver "$work/reference.o"
  done
 done
fi
printf 'Native amd64 callbacks: all pipelines, basic/minimal and independent callback controls pass\n'

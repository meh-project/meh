#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?fresh compiler required}; stdlib=${2:-$root/stdlib}
linker=${AMD64_FREESTANDING_LD:?explicit ELF linker required}
work=$(mktemp -d "${TMPDIR:-/tmp}/meh-amd64-frames.XXXXXX")
cleanup() { result=$?; if [ "$result" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$work"; else printf 'Frame artefacts: %s\n' "$work" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
run() { if ! "$@" > "$work/command.log" 2>&1; then cat "$work/command.log" >&2; exit 1; fi; }
ruby "$root/tests/toolchain/fixtures/amd64_minimal_startup/frames.rb" "$work"
cp "$root/tests/toolchain/fixtures/amd64_minimal_startup/provider.S" "$work/programme/"
sed 's/[.] += 32/. += 16384/' "$root/tests/toolchain/fixtures/amd64_freestanding/kernel.ld" > "$work/heap.ld"
mkdir "$work/deny"
cat > "$work/deny/blocked" <<'DENY'
#!/bin/sh
printf '%s\n' "$0" >> "$AMD64_FRAME_TOOL_LOG"
exit 97
DENY
chmod +x "$work/deny/blocked"
for tool in opt llc llvm-as llvm-link clang clang++; do ln -s blocked "$work/deny/$tool"; done
export AMD64_FRAME_TOOL_LOG="$work/tools.log" MEH_CACHE_DIR="$work/cache"
driver() {
 if [ -n "${AMD64_RAW_RUNNER:-}" ]; then run "$AMD64_RAW_RUNNER" "$1" "$2"
 else run "${CC:-cc}" -std=c11 -O2 -Wall -Wextra -Werror "$2" "$1" -o "$work/check"; run "$work/check"; fi
}
for pipeline in legacy local registers; do
 run env PATH="$work/deny:$PATH" MEH_BACKEND=amd64-native MEH_BACKEND_OBJECT_ONLY=1 MEH_AMD64_PIPELINE="$pipeline" "$compiler" build "$work/scalar/frames.meh" --stdlib "$stdlib" --runtime minimal --target linux/amd64 --force -o "$work/frames.o"
 driver "$work/frames.o" "$work/driver.c"
 run env PATH="$work/deny:$PATH" CC="${AMD64_FREESTANDING_CC:-/usr/bin/clang}" MEH_BACKEND=amd64-native MEH_AMD64_PIPELINE="$pipeline" "$compiler" build "$work/programme/main.meh" --stdlib "$stdlib" --runtime minimal --target linux/amd64 --linker "$linker" --linker-script "$work/heap.ld" --force -o "$work/image"
 if [ -n "${AMD64_EXECUTABLE_RUNNER:-}" ]; then run "$AMD64_EXECUTABLE_RUNNER" "$work/image"; else run "$work/image"; fi
 run env PATH="$work/deny:$PATH" MEH_BACKEND=amd64-native MEH_AMD64_PIPELINE="$pipeline" "$compiler" build "$work/no-globals/main.meh" --stdlib "$stdlib" --runtime minimal --target linux/amd64 --linker "$linker" --linker-script "$work/heap.ld" --force -o "$work/image"
 if [ -n "${AMD64_EXECUTABLE_RUNNER:-}" ]; then run "$AMD64_EXECUTABLE_RUNNER" "$work/image"; else run "$work/image"; fi
 # Recursive graphs still require the runtime stack-growth slice.
 printf 'preserve output\n' > "$work/image"; cp "$work/image" "$work/expected"
 if env MEH_BACKEND=amd64-native MEH_AMD64_PIPELINE="$pipeline" "$compiler" build "$work/recursive/main.meh" --stdlib "$stdlib" --runtime minimal --target linux/amd64 --linker "$linker" --linker-script "$work/heap.ld" --force -o "$work/image" > "$work/reject.log" 2>&1; then
  printf 'Unexpectedly accepted recursion\n' >&2; exit 1
 fi
 grep -Fq 'recursive calls require runtime stack growth' "$work/reject.log" || { cat "$work/reject.log" >&2; exit 1; }
 cmp "$work/expected" "$work/image"
done
test ! -s "$work/tools.log"
if [ -n "${MEH_TEST_LLVM_COMPILER:-}" ] && [ -n "${AMD64_RAW_OPT:-}" ] && [ -n "${AMD64_RAW_LLC:-}" ]; then
 run env MEH_BACKEND=llvm "$MEH_TEST_LLVM_COMPILER" emit-ir "$work/scalar/frames.meh" --stdlib "$stdlib" --freestanding --runtime none --target linux/amd64 --force -o "$work/reference.ll"
 printf '#define FRAME_PREFIX "mehfn.frames."\n' > "$work/reference.c"; cat "$work/driver.c" >> "$work/reference.c"
 for optimisation in O0 O2; do
  passes=verify; if [ "$optimisation" = O2 ]; then passes='default<O2>'; fi
  run "$AMD64_RAW_OPT" "--passes=$passes" "$work/reference.ll" -o "$work/reference.bc"
  run "$AMD64_RAW_LLC" "-$optimisation" -filetype=obj -relocation-model=pic "$work/reference.bc" -o "$work/reference.o"
  driver "$work/reference.o" "$work/reference.c"
 done
fi
printf 'Native amd64 process frames: large live homes, mixed SysV arguments, deep expressions, acyclic calls and owned cleanup pass\n'

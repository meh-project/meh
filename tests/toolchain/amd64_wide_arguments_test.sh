#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?fresh compiler required}; stdlib=${2:-$root/stdlib}
work=$(mktemp -d "${TMPDIR:-/tmp}/meh-amd64-arguments.XXXXXX")
cleanup() { result=$?; if [ "$result" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$work"; else printf 'Argument artefacts: %s\n' "$work" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
run() { if ! "$@" > "$work/command.log" 2>&1; then cat "$work/command.log" >&2; exit 1; fi; }
ruby "$root/tests/toolchain/fixtures/amd64_wide_arguments/generate.rb" "$work"
mkdir "$work/deny"
cat > "$work/deny/blocked" <<'DENY'
#!/bin/sh
printf '%s\n' "$0" >> "$AMD64_ARGUMENT_TOOL_LOG"
exit 97
DENY
chmod +x "$work/deny/blocked"
for tool in opt llc llvm-as llvm-link clang clang++ ld ld.lld; do ln -s blocked "$work/deny/$tool"; done
export AMD64_ARGUMENT_TOOL_LOG="$work/tools.log" MEH_CACHE_DIR="$work/cache"
driver() {
 if [ -n "${AMD64_RAW_RUNNER:-}" ]; then run "$AMD64_RAW_RUNNER" "$1" "$2"
 else run "${CC:-cc}" -std=c11 -O2 -Wall -Wextra -Werror "$2" "$1" -o "$work/check"; run "$work/check"; fi
}
for pipeline in legacy local registers; do
 run env PATH="$work/deny:$PATH" MEH_BACKEND=amd64-native MEH_BACKEND_OBJECT_ONLY=1 MEH_AMD64_PIPELINE="$pipeline" "$compiler" build "$work/main.meh" --stdlib "$stdlib" --target linux/amd64 --force -o "$work/arguments.o"
 ruby - "$work/arguments.o" <<'RUBY'
data=File.binread(ARGV.fetch(0))
%w[gp9 fp9 gp11guard mixed10 argumentOnce].each do |name|
 abort "missing native call body #{name}" unless data.include?(".text.meh.private.arguments.#{name}\0")
end
RUBY
 driver "$work/arguments.o" "$work/driver.c"
 for rejection in parameters call-stack record-result; do
  set -- --target linux/amd64; object_only=1
  if [ "$rejection" = record-result ]; then
   set -- --target none/amd64 --freestanding --runtime basic --linker-script "$root/tests/toolchain/fixtures/amd64_freestanding/kernel.ld"
   object_only=
  fi
  if env MEH_BACKEND=amd64-native MEH_BACKEND_OBJECT_ONLY="$object_only" MEH_AMD64_PIPELINE="$pipeline" "$compiler" build "$work/$rejection.meh" --stdlib "$stdlib" "$@" --force -o "$work/rejected.o" > "$work/reject.log" 2>&1; then
   printf 'Unexpectedly accepted %s\n' "$rejection" >&2; exit 1
  fi
  message='parameters exceed the scalar frame bound'
  if [ "$rejection" = call-stack ]; then message='generated call chain exceeds the scalar stack bound'; fi
  if ! grep -Fq "$message" "$work/reject.log"; then cat "$work/reject.log" >&2; exit 1; fi
 done
done
test ! -s "$work/tools.log"
if [ -n "${MEH_TEST_LLVM_COMPILER:-}" ] && [ -n "${AMD64_RAW_OPT:-}" ] && [ -n "${AMD64_RAW_LLC:-}" ]; then
 run env MEH_BACKEND=llvm "$MEH_TEST_LLVM_COMPILER" emit-ir "$work/main.meh" --stdlib "$stdlib" --freestanding --runtime none --target linux/amd64 --force -o "$work/reference.ll"
 printf '#define ARGUMENT_PREFIX "mehfn.arguments."\n' > "$work/reference.c"; cat "$work/driver.c" >> "$work/reference.c"
 for optimisation in O0 O2; do
  passes=verify; if [ "$optimisation" = O2 ]; then passes='default<O2>'; fi
  run "$AMD64_RAW_OPT" "--passes=$passes" "$work/reference.ll" -o "$work/reference.bc"
  run "$AMD64_RAW_LLC" "-$optimisation" -filetype=obj -relocation-model=pic "$work/reference.bc" -o "$work/reference.o"
  driver "$work/reference.o" "$work/reference.c"
 done
fi
printf 'Native amd64 wide arguments: GP/FP/stack calls, operand order and frame bounds pass\n'

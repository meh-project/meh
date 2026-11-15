#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: amd64_owned_recursion_test.sh COMPILER [STDLIB]}
stdlib=${2:-$root/stdlib}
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
fixture="$root/tests/toolchain/fixtures/morestack_migration"
: > "$work/mehkfile"
cat "$fixture/recursive.meh" "$fixture/owned.meh" > "$work/main.meh"
mkdir "$work/deny"
cat > "$work/deny/blocked" <<'BLOCK'
#!/bin/sh
printf '%s\n' "$0" >> "$MEH_DENIED_TOOL_LOG"
exit 97
BLOCK
chmod +x "$work/deny/blocked"
for tool in opt llc llvm-as llvm-link clang clang++ ld ld.lld; do ln -s blocked "$work/deny/$tool"; done
export MEH_CACHE_DIR="$work/cache" MEH_DENIED_TOOL_LOG="$work/denied.log"
native() {
 run env PATH="$work/deny:$PATH" MEH_BACKEND=amd64-native MEH_BACKEND_OBJECT_ONLY=1 MEH_AMD64_PIPELINE="$pipeline" \
  "$compiler" build "$1" --stdlib "$stdlib" --target linux/amd64 --runtime full --force -o "$2"
}
for diagnostics in false true; do
 run ruby "$fixture/native_owned.rb" "$stdlib" "$work" "$diagnostics"
 cat "$work/owned-layout.h" > "$work/driver.c"
 printf 'static void owned_controls(void);\n' >> "$work/driver.c"
 sed '/^int main(void) {/a\
 owned_controls();' "$fixture/recursive_policy.c" >> "$work/driver.c"
 cat "$fixture/owned_policy.inc" >> "$work/driver.c"
 cat "$fixture/recursive_probe.s" "$fixture/owned_probe.s" > "$work/base.s"
 awk '$0=="meh_morestack:" { found=1; print ".text\n.globl meh_morestack" } found && /^.globl / { exit } found { print } END {if(!found) exit 1}' "$stdlib/runtime/asm/context_linux_x86_64.s" >> "$work/base.s"
 cat "$stdlib/runtime/asm/callback_address_linux_x86_64.s" >> "$work/base.s"
 printf '\n.section .note.GNU-stack,"",@progbits\n' >> "$work/base.s"
 cat "$work/base.s" "$work/bridges.s" > "$work/support.s"
 run "${AMD64_RAW_CLANG:-clang}" --target=x86_64-unknown-linux-gnu -c "$work/support.s" -o "$work/support.o"
 for pipeline in legacy local registers; do
  native "$work/main.meh" "$work/recursion.o"
  native "$work/provider/main.meh" "$work/provider.o"
  run "${AMD64_FREESTANDING_LD:-ld.lld}" -r "$work/recursion.o" "$work/provider.o" "$work/support.o" -o "$work/combined.o"
  run driver "$work/combined.o" "$work/driver.c"
  printf 'PASS owned recursion: %s diagnostics=%s\n' "$pipeline" "$diagnostics"
 done
 # Missing and incompatible callback-frame providers must fail explicitly.
 # Only the completed final link or the execution trap counts, never a timeout.
 for contract in missing incompatible; do
  if [ "$contract" = missing ]; then
   sed '/^ jmp provider.MehRuntimeAmd64CallbackFrames$/d; /^.globl mehfn.MehRuntimeAmd64CallbackFrames$/d; /^mehfn.MehRuntimeAmd64CallbackFrames:$/d' "$work/bridges.s" > "$work/contract.s"
  else
   sed 's/^ jmp provider.MehRuntimeAmd64CallbackFrames$/ xor %eax,%eax; ret/' "$work/bridges.s" > "$work/contract.s"
  fi
  cat "$work/base.s" >> "$work/contract.s"
  run "${AMD64_RAW_CLANG:-clang}" --target=x86_64-unknown-linux-gnu -c "$work/contract.s" -o "$work/contract-support.o"
  run "${AMD64_FREESTANDING_LD:-ld.lld}" -r "$work/recursion.o" "$work/provider.o" "$work/contract-support.o" -o "$work/contract.o"
  rc=0
  driver "$work/contract.o" "$work/driver.c" > "$work/contract.log" 2>&1 || rc=$?
  if [ "$contract" = missing ]; then
   [ "$rc" = 1 ] && grep -F 'undefined reference to' "$work/contract.log" > /dev/null && grep -F 'mehfn.MehRuntimeAmd64CallbackFrames' "$work/contract.log" > /dev/null || { cat "$work/contract.log"; exit 1; }
  else
   [ "$rc" = 132 ] || { cat "$work/contract.log"; printf 'Incompatible provider did not trap\n' >&2; exit 1; }
  fi
 done
 # The same source and C expectations serve as the ordinary LLVM ABI/lifetime oracle.
 if [ -n "${AMD64_RAW_OPT:-}" ] && [ -n "${AMD64_RAW_LLC:-}" ]; then
  if [ ! -x "$work/reference" ]; then
   mkdir "$work/reference-project"
   cp "$root"/mehc/*.meh "$work/reference-project/"
   cp -R "$root/mehc/compiler" "$root/mehc/script" "$root/mehc/asm" "$work/reference-project/"
   cp "$root/tests/toolchain/fixtures/amd64_strings/reference.meh" "$work/reference-project/main.meh"
   : > "$work/reference-project/mehkfile"
   run "$compiler" build "$work/reference-project/main.meh" --stdlib "$stdlib" --static-runtime --static-stdlib --force -o "$work/reference"
  fi
  run "$work/reference" "$work/main.meh" "$stdlib" "$work/reference.ll"
  run "$work/reference" "$work/provider/main.meh" "$stdlib" "$work/provider.ll" provider
  cat "$stdlib/runtime/asm/callback_address_linux_x86_64.s" "$work/bridges.s" > "$work/reference-support.s"
  run "${AMD64_RAW_CLANG:-clang}" --target=x86_64-unknown-linux-gnu -c "$work/reference-support.s" -o "$work/reference-support.o"
  printf '#define LLVM_CONTROL 1\n#define PREFIX "mehfn."\n' > "$work/reference.c"
  cat "$work/driver.c" >> "$work/reference.c"
  for part in reference provider; do
   roots=mehfn.Recur,mehfn.BitRecur,mehfn.MutualA,mehfn.RunOwned,mehfn.OwnedDeaths,mehfn.OwnedMismatch
   if [ "$part" = provider ]; then roots=provider.MehRuntimeAmd64CallbackFrames,provider.Retain,provider.Release,provider.ClassAlloc,provider.ListNew,provider.ListGrow,provider.ListRetain,provider.ListRelease,provider.StrRetain,provider.StrRelease,provider.StrCmp,provider.RuntimeSetArgs,provider.RuntimeStartupArgv,provider.ListTeardownFinish,provider.CoroRootsPush,provider.CoroRootsPop; fi
   run "$AMD64_RAW_OPT" --passes=internalize,globaldce,verify "--internalize-public-api-list=$roots" "$work/$part.ll" -o "$work/$part-base.bc"
  done
  for level in 0 2; do
   passes=verify; if [ "$level" = 2 ]; then passes='default<O2>,verify'; fi
   for part in reference provider; do
    run "$AMD64_RAW_OPT" "--passes=$passes" "$work/$part-base.bc" -o "$work/$part.bc"
    run "$AMD64_RAW_LLC" -O"$level" -filetype=obj -relocation-model=pic "$work/$part.bc" -o "$work/$part-llvm.o"
   done
   run "${AMD64_FREESTANDING_LD:-ld.lld}" -r "$work/reference-llvm.o" "$work/provider-llvm.o" "$work/reference-support.o" -o "$work/llvm.o"
   run driver "$work/llvm.o" "$work/reference.c"
   printf 'PASS owned recursion: LLVM O%s diagnostics=%s\n' "$level" "$diagnostics"
  done
 fi
done
[ ! -s "$work/denied.log" ] || { cat "$work/denied.log" >&2; exit 1; }

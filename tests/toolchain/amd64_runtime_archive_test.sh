#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: amd64_runtime_archive_test.sh COMPILER [STDLIB]}
stdlib=${2:-$root/stdlib}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler";; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib";; esac
work=$(mktemp -d "${TMPDIR:-/tmp}/meh-runtime-archive.XXXXXX")
cleanup() {
 result=$?
 if [ "$result" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$work";
 else printf 'Runtime archive artefacts: %s\n' "$work" >&2; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
run() { if ! "$@" > "$work/command.log" 2>&1; then cat "$work/command.log" >&2; exit 1; fi; }
mkdir "$work/project" "$work/deny"
export MEH_CACHE_DIR="$work/cache" MEH_DENIED_TOOL_LOG="$work/denied.log"
unset MEH_BACKEND_OBJECT_ONLY
: > "$work/mehkfile"
if [ -n "${AMD64_REFERENCE_COMPILER:-}" ]; then cp "$AMD64_REFERENCE_COMPILER" "$work/reference";
else
cp "$root"/mehc/*.meh "$work/project/"
cp -R "$root/mehc/compiler" "$root/mehc/script" "$root/mehc/asm" "$work/project/"
for dir in amd64 arm64 build platform targetimage tooling; do cp -R "$root/mehc/$dir" "$work/project/"; done
cp "$root/tests/toolchain/fixtures/amd64_strings/reference.meh" "$work/project/main.meh"
run env -u MEH_BACKEND "$compiler" build "$work/project" --stdlib "$stdlib" --static-runtime --static-stdlib --force -o "$work/reference"
fi
cp -R "$stdlib" "$work/stdlib"
cat > "$work/deny/blocked" <<'BLOCK'
#!/bin/sh
printf '%s\n' "$0" >> "$MEH_DENIED_TOOL_LOG"
exit 97
BLOCK
chmod +x "$work/deny/blocked"
for tool in opt llc llvm-as llvm-link llvm-extract; do ln -s blocked "$work/deny/$tool"; done
produce() {
 env PATH="$work/deny:$PATH" LLVM_OPT="$work/deny/opt" LLVM_LLC="$work/deny/llc" LLVM_AS="$work/deny/llvm-as" LLVM_LINK="$work/deny/llvm-link" LLVM_EXTRACT="$work/deny/llvm-extract" MEH_BACKEND=amd64-native MEH_AMD64_PIPELINE="$pipeline" MEH_AMD64_CALLABLE_ABI="${policy:-checked}" "$work/reference" "$work/unused.meh" "$work/stdlib" "$work/unused.a" meh_runtime native-runtime-archive
}
execute() {
 if [ -n "${AMD64_RAW_RUNNER:-}" ]; then "$AMD64_RAW_RUNNER" "$archive" "$work/caller.c";
 else "${CC:-cc}" -std=c11 -O2 -Wall -Wextra -Werror -pthread "$work/caller.c" "$archive" -o "$work/check" && "$work/check"; fi
}
check_provider() {
 if ! produce > "$work/provider.txt" 2> "$work/command.log"; then cat "$work/command.log" >&2; exit 1; fi
 archive=$(sed -n '1p' "$work/provider.txt")
 [ -f "$archive" ] && [ -f "$(dirname "$archive")/meh_runtime.h" ]
 for line in 2 3 4; do
  value=$(sed -n "${line}p" "$work/provider.txt")
  case "$value" in ''|*[!0-9]*) cat "$work/provider.txt" >&2; exit 1;; esac
 done
 {
  printf '#define EXPECTED_COMPILER_ABI %s\n' "$(sed -n '2p' "$work/provider.txt")"
  printf '#define EXPECTED_RUNTIME_ABI %s\n' "$(sed -n '3p' "$work/provider.txt")"
  printf '#define EXPECTED_DIAGNOSTICS %s\n' "$(sed -n '4p' "$work/provider.txt")"
  if [ "${source_probe:-0}" = 1 ]; then printf '#define EXPECT_SOURCE_PROBE 1\n'; fi
  cat "$(dirname "$archive")/meh_runtime.h" "$root/tests/toolchain/fixtures/amd64_strings/runtime_archive.c"
 } > "$work/caller.c"
 run execute
 cat "$work/command.log"
 [ ! -s "$work/denied.log" ] || { cat "$work/denied.log" >&2; exit 1; }
}
for pipeline in legacy local registers; do
 cp "$stdlib/runtime/runtime.meh" "$work/stdlib/runtime/runtime.meh"
 source_probe=0
 check_provider
 printf 'PASS fresh native runtime provider: %s\n' "$pipeline"
 check_provider
 printf 'PASS repeated native runtime provider: %s\n' "$pipeline"
 # Reuse the producer cache after changing a real runtime dependency.
 printf '\nfn NativeArchiveProbe() int64 { ret 7 }\n' >> "$work/stdlib/runtime/runtime.meh"
 source_probe=1
 check_provider
 printf 'PASS changed runtime source replaces cached provider: %s\n' "$pipeline"
done

cp "$archive" "$work/verified.a"
cp "$(dirname "$archive")/meh_runtime.h" "$work/verified.h"
policy=closed
if produce > "$work/negative.log" 2>&1; then printf 'Closed ABI unexpectedly packaged a native runtime\n' >&2; exit 1; fi
grep -q 'amd64-native library packaging requires a checked Linux or FreeBSD runtime archive in auto or full mode' "$work/negative.log"
[ ! -s "$work/denied.log" ]
cmp "$archive" "$work/verified.a"
cmp "$(dirname "$archive")/meh_runtime.h" "$work/verified.h"
printf 'PASS unsupported native ABI rejects without LLVM or output replacement\n'

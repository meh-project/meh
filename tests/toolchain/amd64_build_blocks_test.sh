#!/bin/sh
set -eu
compiler=${1:?fresh native Linux compiler required}
stdlib=${2:?standard library required}
case "$(uname -s):$(uname -m)" in Linux:x86_64|Linux:amd64) ;; *) printf 'Requires a Linux amd64 host\n' >&2; exit 77;; esac
limit=$(command -v timeout)
work=$(mktemp -d "${TMPDIR:-/tmp}/meh-amd64-build-blocks.XXXXXX")
cleanup() { status=$?; if [ "$status" = 0 ] && [ "${MEH_KEEP_TEST_ARTIFACTS:-}" != 1 ]; then rm -rf "$work"; else printf 'Build-block artefacts: %s\n' "$work" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir -p "$work/project" "$work/deny/bin"
cat > "$work/deny/bin/blocked" <<'BLOCK'
#!/bin/sh
printf '%s\n' "$0" >> "$MEH_DENIED_TOOL_LOG"
exit 97
BLOCK
chmod +x "$work/deny/bin/blocked"
for tool in opt llc clang clang++ llvm-ar llvm-as llvm-link llvm-extract llvm-strip ld.lld; do ln -s blocked "$work/deny/bin/$tool"; done
export TMPDIR="${TMPDIR:-/tmp}" MEH_CACHE_DIR="$work/cache" MEH_BACKEND=amd64-native MEH_AMD64_PIPELINE=registers MEH_LLVM_PREFIX="$work/deny" MEH_DENIED_TOOL_LOG="$work/denied.log" MEH_BLOCK_RECORD="$work/record"
export PATH="$work/deny/bin:$PATH"
unset CC CXX STRIP
cat > "$work/project/main.meh" <<'MEH'
@inc os
@build
{
 path=os.Envstr("MEH_BLOCK_RECORD","")
 problem=os.Writefile(path,build.OS()+"/"+build.Arch())
 if problem!=nil { eprintln(problem); exit(91) }
 value=os.Envstr("MEH_BUILD_BLOCK_VALUE","")
 if value=="bad" { println("invalid block output") }
 println("VALUE="+value)
}
fn main() { println(build.VALUE()) }
MEH
: > "$work/project/mehkfile"
block_parent_runtime=full
build() { "$limit" -k 5 180 "$compiler" build "$work/project/main.meh" --stdlib "$stdlib" --runtime "$block_parent_runtime" --static-runtime --static-stdlib --strip never -o "$work/programme" "$@"; }
for value in alpha beta beta; do
 export MEH_AMD64_CALLABLE_ABI=checked MEH_BACKEND_OBJECT_ONLY=0 MEH_BUILD_BLOCK_VALUE="$value"
 if ! build > "$work/build.log" 2>&1; then cat "$work/build.log" >&2; exit 1; fi
 printf 'linux/x86_64' > "$work/expected-record"; cmp "$work/expected-record" "$work/record"
 "$limit" -k 2 15 "$work/programme" > "$work/stdout"
 printf '%s\n' "$value" > "$work/expected"; cmp "$work/expected" "$work/stdout"
done
cp "$work/programme" "$work/preserved"
reject() {
 diagnostic=$1; shift
 rm -f "$work/record"
 status=0; build "$@" > "$work/rejected.log" 2>&1 || status=$?
 if [ "$status" != 1 ] || ! grep -Fq "$diagnostic" "$work/rejected.log"; then cat "$work/rejected.log" >&2; printf 'Expected rejection returned %s\n' "$status" >&2; exit 1; fi
 cmp "$work/preserved" "$work/programme"
 cmp "$work/expected-record" "$work/record"
}
MEH_BUILD_BLOCK_VALUE=beta; export MEH_BUILD_BLOCK_VALUE
MEH_AMD64_CALLABLE_ABI=closed; export MEH_AMD64_CALLABLE_ABI
reject 'native hosted executables require MEH_AMD64_CALLABLE_ABI=checked'
MEH_AMD64_CALLABLE_ABI=checked MEH_BACKEND_OBJECT_ONLY=1; export MEH_AMD64_CALLABLE_ABI MEH_BACKEND_OBJECT_ONLY
reject 'object-only output requires a scalar library without main'
MEH_BACKEND_OBJECT_ONLY=0 MEH_BUILD_BLOCK_VALUE=bad; export MEH_BACKEND_OBJECT_ONLY MEH_BUILD_BLOCK_VALUE
reject '@build output must contain KEY=VALUE lines'
# Reuse one block source/cache with a different parent target. Stop at parent
# analysis so this needs no foreign linker or target runtime.
cp "$work/project/main.meh" "$work/native-source"
sed 's/fn main().*/fn KernelMain() { unknownBuildBoundaryProbe() }/' "$work/project/main.meh" > "$work/cross-source"
mv "$work/cross-source" "$work/project/main.meh"
printf 'freebsd/x86_64' > "$work/expected-record"
MEH_BUILD_BLOCK_VALUE=beta MEH_AMD64_CALLABLE_ABI=closed MEH_BACKEND_OBJECT_ONLY=1
export MEH_BUILD_BLOCK_VALUE MEH_AMD64_CALLABLE_ABI MEH_BACKEND_OBJECT_ONLY
reject 'unknownBuildBoundaryProbe' --target x86_64-unknown-freebsd --linker /missing-target-linker
[ ! -s "$work/denied.log" ] || { cat "$work/denied.log"; exit 1; }
# An explicit LLVM request must retain its own tool requirements.
status=0
cp "$work/native-source" "$work/project/main.meh"
MEH_BACKEND_OBJECT_ONLY=0; export MEH_BACKEND_OBJECT_ONLY
MEH_BACKEND=llvm MEH_DENIED_TOOL_LOG="$work/llvm-denied.log" build > "$work/llvm.log" 2>&1 || status=$?
if [ "$status" != 1 ] || ! grep -Fq 'opt' "$work/llvm.log" || [ ! -s "$work/llvm-denied.log" ]; then cat "$work/llvm.log" >&2; exit 1; fi
cmp "$work/preserved" "$work/programme"
printf 'Native Linux build blocks: environment, warm inputs, target metadata, parent ABI/object policy, output preservation and explicit LLVM selection passed\n'

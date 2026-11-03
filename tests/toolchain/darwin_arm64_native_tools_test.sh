#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: darwin_arm64_native_tools_test.sh COMPILER STDLIB LIBRARY_DIR}
stdlib=${2:?usage: darwin_arm64_native_tools_test.sh COMPILER STDLIB LIBRARY_DIR}
libraries=${3:?usage: darwin_arm64_native_tools_test.sh COMPILER STDLIB LIBRARY_DIR}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
case "$libraries" in /*) ;; *) libraries="$PWD/$libraries" ;; esac
[ "$(uname -s):$(uname -m)" = Darwin:arm64 ] || exit 0
tmp=$(mktemp -d /tmp/meh-native-tools-lazy.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Native tool artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
fail() { cat "$tmp/build.log" >&2; printf 'native tools: %s\n' "$*" >&2; exit 1; }
timeout=$(command -v gtimeout || command -v timeout || true)
[ -n "$timeout" ] || { echo 'timeout is required' >&2; exit 1; }
[ -f "$libraries/libmeh_runtime.dylib" ] && [ -f "$libraries/libmeh_std.dylib" ] || { echo 'provide existing RT/Std libraries' >&2; exit 1; }
mkdir -p "$tmp/libraries" "$tmp/poison/bin"
cp "$libraries/libmeh_runtime.dylib" "$libraries/libmeh_std.dylib" "$tmp/libraries/"
export DYLD_LIBRARY_PATH="$tmp/libraries" LIBRARY_PATH="$tmp/libraries"
export MEH_CACHE_DIR="$tmp/cache" MEH_TOOL_LOG="$tmp/tools.log" MEH_BACKEND= MEH_TRACE_PHASES=1
unset MEH_BACKEND_OBJECT_ONLY
# Every existing prefix tool wins over hardcoded installed-tool fallbacks.
for tool in llvm-mc opt llc clang clang++ llvm-strip dsymutil llvm-ar llvm-nm llvm-objcopy llvm-readelf; do
	cat > "$tmp/poison/bin/$tool" <<'EOF'
#!/bin/sh
printf '%s\n' "$0 $*" >> "$MEH_TOOL_LOG"
exit 23
EOF
	chmod +x "$tmp/poison/bin/$tool"
done
cat > "$tmp/linker" <<'EOF'
#!/bin/sh
exec /usr/bin/ld "$@"
EOF
chmod +x "$tmp/linker"
printf 'fn main() int64 { value:int64 = 3; ret value + 4 }\n' > "$tmp/main.meh"
: > "$MEH_TOOL_LOG"
build() {
	"$timeout" -k 5 90 "$compiler" build "$tmp/main.meh" --stdlib "$stdlib" --runtime full --strip never \
		--linker "$tmp/linker" --verbose -o "$tmp/program" "$@" > "$tmp/build.log" 2>&1
}
# An already installed runtime prevents compiler/runtime bootstrapping from
# disguising which tools belong to the primary source producer.
MEH_LLVM_PREFIX="$tmp/poison" CC="$tmp/missing-c" CXX="$tmp/missing-cxx" build --debug-info || fail 'native build selected an LLVM tool'
[ ! -s "$MEH_TOOL_LOG" ] || fail 'native build invoked a poisoned tool'
grep -Eq '^MEH_METRIC 1 modules .* arm64-object-native$' "$tmp/build.log" || fail 'native scalar producer was not selected'
status=0
MEH_LEAK=1 "$timeout" -k 5 15 "$tmp/program" > "$tmp/stdout" 2> "$tmp/stderr" || status=$?
[ "$status" = 7 ] || fail "native executable returned $status instead of 7"
[ ! -s "$tmp/stdout" ] || fail 'native executable produced unexpected output'
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/leak.expected"
cmp "$tmp/leak.expected" "$tmp/stderr" || fail 'native executable produced unexpected leak diagnostics'
canonical_tmp=$(CDPATH= cd -- "$tmp" && pwd -P)
key="$tmp/cache/build${canonical_tmp}/darwin-arm64/program.key"
[ -f "$key" ] || fail 'native build did not publish its cache key'
cp "$key" "$tmp/original.key"
# Debug bundles deliberately rebuild; the published fingerprint must still
# remain stable when only unused compiler settings or LLVM tool bytes change.
printf '\n# unused LLVM identity changed\n' >> "$tmp/poison/bin/llvm-mc"
MEH_LLVM_PREFIX="$tmp/poison" CC="$tmp/other-c" CXX="$tmp/other-cxx" build --debug-info || fail 'unused tools affected native build'
cmp "$key" "$tmp/original.key" || fail 'unused compiler changed native cache identity'
printf '\n# selected linker identity changed\n' >> "$tmp/linker"
MEH_LLVM_PREFIX="$tmp/poison" build --debug-info || fail 'selected linker rebuild failed'
if cmp -s "$key" "$tmp/original.key"; then fail 'selected linker content did not affect cache identity'; fi
[ ! -s "$MEH_TOOL_LOG" ] || fail 'native rebuild invoked a poisoned tool'
# Backend overrides still select LLVM before the native producer can run.
if MEH_BACKEND=llvm MEH_LLVM_PREFIX="$tmp/poison" build --debug-info; then fail 'explicit LLVM backend bypassed its selected tools'; fi
grep -q 'missing or rejected opt' "$tmp/build.log" || fail 'explicit LLVM backend did not validate opt'
grep -q '/opt --version' "$MEH_TOOL_LOG" || fail 'explicit LLVM backend did not inspect selected opt'
MEH_BACKEND=
: > "$MEH_TOOL_LOG"
# An object has no link, strip or debug-bundle phase, even when explicitly
# selected downstream tools are unavailable.
MEH_BACKEND_OBJECT_ONLY=1 MEH_LLVM_PREFIX="$tmp/poison" build --debug-info --strip always \
	--linker "$tmp/missing-linker" --cc "$tmp/missing-c" --cxx "$tmp/missing-cxx" -o "$tmp/object.o" || fail 'object-only build selected unused tools'
file "$tmp/object.o" | grep -q 'Mach-O 64-bit object arm64' || fail 'object-only build did not write an arm64 object'
[ ! -s "$MEH_TOOL_LOG" ] || fail 'object-only build invoked an LLVM tool'
unset MEH_BACKEND_OBJECT_ONLY
# A compiler project invoked from its own directory must generate providers
# from its selected sources, rather than borrow installed library images.
mkdir -p "$tmp/compiler/mehc" "$tmp/compiler/stdlib/os"
: > "$tmp/compiler/stdlib/os/os.meh"
cat > "$tmp/compiler/mehc/mehkfile" <<'EOF'
@inc mehk
fn targets() {
	p = mehk.Project("example.com/compiler")
	b = p.Binary("program")
	b.Source("main.meh")
	mehk.AddProject(p)
}
EOF
printf 'fn main() { println(42) }\n' > "$tmp/compiler/mehc/main.meh"
(
	cd "$tmp/compiler/mehc"
	MEH_LLVM_PREFIX="$tmp/poison" "$timeout" -k 5 180 "$compiler" build \
		--stdlib "$stdlib" --cc /usr/bin/clang --cxx /usr/bin/clang++ > "$tmp/compiler.log" 2>&1
) || { cat "$tmp/compiler.log" >&2; fail 'compiler-directory provider build failed'; }
[ -f "$tmp/compiler/mehc/libmeh_runtime.dylib" ] && [ -f "$tmp/compiler/mehc/libmeh_std.dylib" ] || fail 'compiler-directory build borrowed installed providers'
[ "$("$tmp/compiler/mehc/program")" = 42 ] || fail 'compiler-directory executable failed'
[ ! -s "$MEH_TOOL_LOG" ] || fail 'compiler-directory libraries invoked an LLVM tool'
# The general producer also builds and reuses its cache without LLVM tools.
MEH_LLVM_PREFIX="$tmp/poison" build || fail 'native general build selected an LLVM tool'
grep -Eq '^MEH_METRIC 1 modules .* arm64-object-native$' "$tmp/build.log" || fail 'native general producer was not selected'
MEH_LLVM_PREFIX="$tmp/poison" build || fail 'native general warm build failed'
grep -qi cached "$tmp/build.log" || fail 'native general cache was not populated'
[ ! -s "$MEH_TOOL_LOG" ] || fail 'native general build invoked a poisoned tool'
printf 'Native tools: lazy LLVM validation, selected linker identity, unused compiler identities and general native caching passed\n'

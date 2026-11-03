#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
case "$(uname -s):$(uname -m)" in
	Darwin:arm64) ;;
	*) echo 'darwin_arm64_debug_info_test: omitted (requires Darwin/arm64)'; exit 0 ;;
esac

compiler=${1:?usage: darwin_arm64_debug_info_test.sh COMPILER STDLIB [NATIVE_LINKER]}
stdlib=${2:?usage: darwin_arm64_debug_info_test.sh COMPILER STDLIB [NATIVE_LINKER]}
linker=${3:-}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
case "$stdlib" in /*) ;; *) stdlib="$PWD/$stdlib" ;; esac
timeout=$(command -v gtimeout || command -v timeout || true)
lldb=$(command -v lldb || true)
dwarfdump=$(xcrun --find dwarfdump 2>/dev/null || true)
[ -x "$compiler" ] && [ -d "$stdlib" ] && [ -n "$timeout" ] && [ -n "$lldb" ] && [ -n "$dwarfdump" ] || {
	echo 'darwin_arm64_debug_info_test: compiler, stdlib, timeout, lldb and dwarfdump are required' >&2
	exit 1
}

fixture="$root/tests/toolchain/fixtures/darwin_arm64_debug_info"
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-darwin-debug-info.XXXXXX")
tmp=$(CDPATH= cd -- "$tmp" && pwd)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Darwin debug artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
printf '7\n' > "$tmp/expected.stdout"
: > "$tmp/expected.stderr"
if ! go build -o "$tmp/check-lines" "$root/tests/toolchain/dwarf_line_check.go" > "$tmp/check-lines.build.log" 2>&1; then
	cat "$tmp/check-lines.build.log" >&2
	exit 1
fi
loop_line=$(awk '/total \+= index \+ 1/ { print NR; exit }' "$fixture/main.meh")
call_line=$(awk '/ret helpers\.ImportedDebugValue/ { print NR; exit }' "$fixture/main.meh")
imported_line=$(awk '/ret value \+ 1/ { print NR; exit }' "$fixture/helpers.meh")
[ -n "$loop_line" ] && [ -n "$call_line" ] && [ -n "$imported_line" ] || {
	echo 'darwin_arm64_debug_info_test: fixture breakpoint lines were not found' >&2
	exit 1
}

for backend in darwin-arm64 llvm; do
	executable="$tmp/$backend"
	set --
	if [ "$backend" = darwin-arm64 ] && [ -n "$linker" ]; then set -- --linker "$linker"; fi
	if ! MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/cache-$backend" \
		"$timeout" -k 5 90 "$compiler" build "$fixture/main.meh" --stdlib "$stdlib" \
		--static-runtime --static-stdlib --runtime full --debug-info --emit-asm --force "$@" -o "$executable" \
		> "$tmp/$backend.build.log" 2>&1; then
		cat "$tmp/$backend.build.log" >&2
		echo "darwin_arm64_debug_info_test: $backend debug build failed or timed out" >&2
		exit 1
	fi
	set +e
	"$timeout" -k 2 10 "$executable" > "$tmp/$backend.stdout" 2> "$tmp/$backend.stderr"
	rc=$?
	set -e
	if [ "$rc" -ne 0 ] || ! cmp -s "$tmp/expected.stdout" "$tmp/$backend.stdout" ||
		! cmp -s "$tmp/expected.stderr" "$tmp/$backend.stderr"; then
		cat "$tmp/$backend.stdout" "$tmp/$backend.stderr" >&2
		echo "darwin_arm64_debug_info_test: $backend debug executable failed or changed output (status $rc)" >&2
		exit 1
	fi
done
cmp -s "$tmp/darwin-arm64.stdout" "$tmp/llvm.stdout" || {
	echo 'darwin_arm64_debug_info_test: direct and LLVM stdout differs' >&2; exit 1;
}
cmp -s "$tmp/darwin-arm64.stderr" "$tmp/llvm.stderr" || {
	echo 'darwin_arm64_debug_info_test: direct and LLVM stderr differs' >&2; exit 1;
}

check_native_debug()
{
	assembly="$tmp/darwin-arm64.s"
	if ! grep -Fq '.section __DWARF,__debug_line,regular,debug' "$assembly" ||
		! grep -Fq '.section __LD,__compact_unwind,regular,debug' "$assembly" ||
		! grep -Fq '.section __TEXT,__eh_frame,coalesced,no_toc+strip_static_syms+live_support' "$assembly" ||
		grep -Eq '^[[:space:]]*\.(file|loc|cfi_[[:alnum:]_]+)([[:space:]]|$)' "$assembly"; then
		echo 'darwin_arm64_debug_info_test: native assembly must contain typed line/unwind data without .file/.loc/.cfi directives' >&2
		exit 1
	fi
	if ! "$timeout" -k 2 30 "$dwarfdump" --verify "$tmp/darwin-arm64.dSYM" > "$tmp/dwarf.verify.log" 2>&1; then
		cat "$tmp/dwarf.verify.log" >&2
		echo 'darwin_arm64_debug_info_test: DWARF verification failed' >&2
		exit 1
	fi
	"$tmp/check-lines" --source "$tmp/darwin-arm64.dSYM/Contents/Resources/DWARF/darwin-arm64" \
		"$fixture/main.meh:$loop_line" "$fixture/main.meh:$call_line" "$fixture/helpers.meh:$imported_line"
}

check_native_debug

check_lldb()
{
	log=$1
	if ! "$timeout" -k 3 30 "$lldb" --batch \
		-o "breakpoint set --one-shot true --file main.meh --line $loop_line" \
		-o "breakpoint set --one-shot true --file main.meh --line $call_line" \
		-o "breakpoint set --one-shot true --file helpers.meh --line $imported_line" \
		-o run -o 'thread backtrace' -o continue -o 'thread backtrace' \
		-o continue -o 'thread backtrace' -o continue -- "$tmp/darwin-arm64" > "$log" 2>&1; then
		cat "$log" >&2
		echo 'darwin_arm64_debug_info_test: LLDB source-breakpoint session failed or timed out' >&2
		exit 1
	fi
	stops=$(grep -Ec 'stop reason = .*breakpoint' "$log" || true)
	if [ "$stops" -lt 3 ] || ! grep -Fq "main.meh:$loop_line" "$log" ||
		! grep -Fq "main.meh:$call_line" "$log" ||
		! grep -Fq "helpers.meh:$imported_line" "$log" ||
		! grep -Fq 'DebugFlow' "$log" ||
		! grep -Fq 'ImportedDebugValue' "$log"; then
		cat "$log" >&2
		echo 'darwin_arm64_debug_info_test: LLDB did not stop and backtrace at all three source locations' >&2
		exit 1
	fi
}

check_lldb "$tmp/lldb.log"

# A warm-cache build must recreate debug companion artifacts if they were removed.
for backend in darwin-arm64 llvm; do
	executable="$tmp/$backend"
	dsym="$executable.dSYM"
	if [ ! -d "$dsym" ]; then
		echo "darwin_arm64_debug_info_test: $backend debug build produced no dSYM bundle" >&2
		exit 1
	fi
	# Only remove the companion produced in this test's temporary directory.
	rm -rf "$dsym"
	set --
	if [ "$backend" = darwin-arm64 ] && [ -n "$linker" ]; then set -- --linker "$linker"; fi
	if ! MEH_BACKEND="${backend#darwin-arm64}" MEH_CACHE_DIR="$tmp/cache-$backend" \
		"$timeout" -k 5 90 "$compiler" build "$fixture/main.meh" --stdlib "$stdlib" \
		--static-runtime --static-stdlib --runtime full --debug-info --emit-asm "$@" -o "$executable" \
		> "$tmp/$backend.warm.build.log" 2>&1; then
		cat "$tmp/$backend.warm.build.log" >&2
		echo "darwin_arm64_debug_info_test: warm $backend debug build failed or timed out" >&2
		exit 1
	fi
	if [ ! -d "$dsym" ]; then
		cat "$tmp/$backend.warm.build.log" >&2
		echo "darwin_arm64_debug_info_test: warm $backend build did not regenerate its dSYM bundle" >&2
		exit 1
	fi
	"$dwarfdump" --uuid "$executable" "$dsym" > "$tmp/$backend.warm.uuid.log"
	if [ "$(awk '/^UUID:/ { print $2 }' "$tmp/$backend.warm.uuid.log" | wc -l)" -ne 2 ] ||
		[ "$(awk '/^UUID:/ { print $2 }' "$tmp/$backend.warm.uuid.log" | sort -u | wc -l)" -ne 1 ]; then
		cat "$tmp/$backend.warm.uuid.log" >&2
		echo "darwin_arm64_debug_info_test: warm $backend bundle UUID differs from executable" >&2
		exit 1
	fi
	if ! "$timeout" -k 2 10 "$executable" > "$tmp/$backend.warm.stdout" 2> "$tmp/$backend.warm.stderr" ||
		! cmp -s "$tmp/expected.stdout" "$tmp/$backend.warm.stdout" ||
		! cmp -s "$tmp/expected.stderr" "$tmp/$backend.warm.stderr"; then
		cat "$tmp/$backend.warm.stdout" "$tmp/$backend.warm.stderr" >&2
		echo "darwin_arm64_debug_info_test: warm $backend executable changed output or failed" >&2
		exit 1
	fi
done
check_native_debug
check_lldb "$tmp/warm.lldb.log"

# An explicitly selected C compiler may emit DWARF too. Its object must remain
# accessible until dsymutil has copied its source rows into the final bundle.
mkdir "$tmp/foreign" "$tmp/compiler tools"
cat > "$tmp/foreign/main.meh" <<'MEH'
extern fn foreignDebug(value:int64) int64
@impl c foreignDebug "foreign.c"
fn main() int64 { ret foreignDebug(6) - 7 }
MEH
cat > "$tmp/foreign/foreign.c" <<'C'
#include <stdint.h>
int64_t foreignDebug(int64_t value) { return value + 1; }
C
cat > "$tmp/compiler tools/cc" <<'SH'
#!/bin/sh
exec /usr/bin/clang -gdwarf-4 "$@"
SH
chmod +x "$tmp/compiler tools/cc"
if ! MEH_BACKEND= MEH_CACHE_DIR="$tmp/cache-darwin-arm64" \
	"$timeout" -k 5 90 "$compiler" build "$tmp/foreign/main.meh" --stdlib "$stdlib" \
	--static-runtime --static-stdlib --runtime none --debug-info --strip always \
	--cc "$tmp/compiler tools/cc" "$@" -o "$tmp/foreign-debug" > "$tmp/foreign.build.log" 2>&1; then
	cat "$tmp/foreign.build.log" >&2; exit 1
fi
"$tmp/check-lines" --source "$tmp/foreign-debug.dSYM/Contents/Resources/DWARF/foreign-debug" \
	"$tmp/foreign/main.meh:3" "$tmp/foreign/foreign.c:2"
"$dwarfdump" --verify "$tmp/foreign-debug.dSYM" > "$tmp/foreign.verify.log" 2>&1
/usr/bin/codesign --verify --strict "$tmp/foreign-debug"
"$timeout" -k 2 10 "$tmp/foreign-debug"

echo 'darwin_arm64_debug_info_test: typed and verified line data, source breakpoints, imported-file backtraces, foreign C debug rows and warm-cache dSYM regeneration pass; LLVM output matches'

#!/bin/bash
# Check the target default, override, obsolete selectors and shared-cache reuse.
set -euo pipefail
unset MEH_BACKEND_OBJECT_ONLY
compiler=${1:?usage: backend_selection_test.sh COMPILER STDLIB}
stdlib=${2:?usage: backend_selection_test.sh COMPILER STDLIB}
[[ $(uname -s) == Darwin && $(uname -m) == arm64 ]] || exit 0
work=$(mktemp -d "${TMPDIR:-/tmp}/meh-backend-selection.XXXXXX")
trap 'rc=$?; if (( rc == 0 )); then rm -rf "$work"; else echo "preserving backend selection artifacts: $work" >&2; fi' EXIT
printf 'fn main() int64 { ret 7 }\n' > "$work/main.meh"
export MEH_CACHE_DIR="$work/cache"
fail() { cat "$work"/*.log >&2; echo "error: $*" >&2; exit 1; }
build() {
	local label=$1; shift
	if ! "$compiler" build "$work/main.meh" -o "$work/program" --stdlib "$stdlib" \
		--static-runtime --static-stdlib --verbose "$@" > "$work/$label.log" 2>&1; then fail "$label build failed"; fi
}
uses_tool() { grep -Eq "(^|[ /])$2([[:space:]]|$)" "$work/$1.log"; }
(
	unset MEH_BACKEND
	build native --force
)
uses_tool native llvm-mc || fail 'native default did not assemble directly'
# The first build prepares LLVM runtime dependencies; check the warm direct path.
MEH_BACKEND= build explicit -T darwin/arm64 --force
uses_tool explicit llvm-mc || fail 'explicit Darwin/arm64 did not assemble directly'
if uses_tool explicit opt || uses_tool explicit llc; then fail 'warm direct build invoked opt or llc'; fi
MEH_BACKEND=llvm build llvm
uses_tool llvm opt && uses_tool llvm llc || fail 'LLVM reused direct cache or did not use LLVM tools'
MEH_BACKEND= build direct-again
uses_tool direct-again llvm-mc || fail 'direct build reused LLVM cache'
MEH_BACKEND= build direct-cached
grep -qi cached "$work/direct-cached.log" || fail 'direct cache was not reusable'
MEH_BACKEND= MEH_BACKEND_OBJECT_ONLY=1 build object --force
file "$work/program" | grep -q 'Mach-O 64-bit object arm64' || fail 'object-only output is not an arm64 object'
# A second Darwin architecture exercises the non-direct target default.
MEH_BACKEND= build x86 -T darwin/x86_64 --force
uses_tool x86 opt && uses_tool x86 llc || fail 'Darwin/x86_64 default did not use LLVM'
# Tool rejection happens before target library discovery or code generation.
mkdir -p "$work/missing/bin"
printf "#!/bin/sh\nexit 1\n" > "$work/missing/bin/opt"
chmod +x "$work/missing/bin/opt"
if MEH_BACKEND= MEH_LLVM_PREFIX="$work/missing" "$compiler" build "$work/main.meh" -T linux/arm64 --stdlib "$stdlib" > "$work/linux.log" 2>&1; then
	fail "Linux/arm64 bypassed LLVM tool validation"
fi
grep -q "missing or rejected opt" "$work/linux.log" || fail "Linux/arm64 did not select LLVM"
MEH_BACKEND= MEH_BACKEND_OBJECT_ONLY=1 MEH_LLVM_PREFIX="$work/missing" build without-opt --force
uses_tool without-opt llvm-mc || fail "direct object build required opt"
printf "#!/bin/sh\nexit 1\n" > "$work/missing/bin/llvm-mc"
chmod +x "$work/missing/bin/llvm-mc"
if MEH_BACKEND= MEH_LLVM_PREFIX="$work/missing" "$compiler" build "$work/main.meh" --stdlib "$stdlib" > "$work/missing-direct.log" 2>&1; then
	fail "accepted unavailable direct assembler"
fi
grep -q "missing or rejected llvm-mc" "$work/missing-direct.log" || fail "direct assembler failure was hidden"
for selector in darwin-arm64 unknown; do
	if MEH_BACKEND=$selector "$compiler" build "$work/main.meh" -o "$work/invalid" --stdlib "$stdlib" > "$work/invalid-$selector.log" 2>&1; then
		fail "accepted invalid selector $selector"
	fi
done
grep -q "now select direct code generation automatically" "$work/invalid-darwin-arm64.log" || fail "obsolete selector diagnostic missing"
grep -q "unknown MEH_BACKEND" "$work/invalid-unknown.log" || fail "unknown selector diagnostic missing"
printf "backend selection: target defaults, LLVM override, cache isolation and diagnostics passed\n"

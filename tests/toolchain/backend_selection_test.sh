#!/bin/bash
# Check the target default, override, obsolete selectors and shared-cache reuse.
set -euo pipefail
unset MEH_BACKEND_OBJECT_ONLY
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: backend_selection_test.sh COMPILER STDLIB}
stdlib=${2:?usage: backend_selection_test.sh COMPILER STDLIB}
[[ $(uname -s) == Darwin && $(uname -m) == arm64 ]] || exit 0
work=$(mktemp -d "${TMPDIR:-/tmp}/meh-backend-selection.XXXXXX")
trap 'rc=$?; if (( rc == 0 )); then rm -rf "$work"; else echo "preserving backend selection artifacts: $work" >&2; fi' EXIT
printf 'fn main() int64 { ret 7 }\n' > "$work/main.meh"
export MEH_CACHE_DIR="$work/cache" MEH_TRACE_PHASES=1
fail() { cat "$work"/*.log >&2; echo "error: $*" >&2; exit 1; }
build() {
	local label=$1; shift
	if ! "$compiler" build "$work/main.meh" -o "$work/program" --stdlib "$stdlib" \
		--static-runtime --static-stdlib --verbose "$@" > "$work/$label.log" 2>&1; then fail "$label build failed"; fi
}
uses_tool() { grep -Eq "(^|[ /])$2([[:space:]]|$)" "$work/$1.log"; }
native_object() { grep -Eq '^MEH_PHASE END .* ok .* arm64-object$' "$work/$1.log"; }
(
	unset MEH_BACKEND
	build native --force
)
native_object native || fail 'native default did not emit its object directly'
MEH_BACKEND= build explicit -T darwin/arm64 --force
native_object explicit || fail 'explicit Darwin/arm64 did not emit its object directly'
if uses_tool explicit opt || uses_tool explicit llc; then fail 'warm direct build invoked opt or llc'; fi
MEH_BACKEND=llvm build llvm
uses_tool llvm opt && uses_tool llvm llc || fail 'LLVM reused direct cache or did not use LLVM tools'
MEH_BACKEND= build direct-again
native_object direct-again || fail 'direct build reused LLVM cache'
MEH_BACKEND= build direct-cached
grep -qi cached "$work/direct-cached.log" || fail 'direct cache was not reusable'
MEH_BACKEND= MEH_BACKEND_OBJECT_ONLY=1 build object --force
file "$work/program" | grep -q 'Mach-O 64-bit object arm64' || fail 'object-only output is not an arm64 object'
# A second Darwin architecture exercises the non-direct target default.
MEH_BACKEND= build x86 -T darwin/x86_64 --force
uses_tool x86 opt && uses_tool x86 llc || fail 'Darwin/x86_64 default did not use LLVM'
mkdir -p "$work/missing/bin"
printf "#!/bin/sh\nexit 97\n" > "$work/missing/bin/opt"
chmod +x "$work/missing/bin/opt"
ln -s opt "$work/missing/bin/llc"
linker=$(sh "$root/scripts/llvm-tool.sh" ld.lld)
mv "$work/main.meh" "$work/hosted.source"
for platform in linux freebsd; do
	cp "$work/hosted.source" "$work/main.meh"
	MEH_BACKEND= MEH_LLVM_PREFIX="$work/missing" build "$platform" -T "$platform/arm64" --runtime none --linker "$linker" --force
	file "$work/program" | grep -q 'ELF 64-bit.*ARM aarch64' || fail "$platform/arm64 did not produce an AArch64 ELF image"
	if uses_tool "$platform" opt || uses_tool "$platform" llc; then fail "$platform/arm64 invoked LLVM code generation"; fi
done
printf 'fn Entry() int64 { ret 42 }\n' > "$work/main.meh"
MEH_BACKEND= MEH_LLVM_PREFIX="$work/missing" build ennui -T ennui/arm64 --format encl3 --force
[[ $(head -c4 "$work/program.encl") == ENCL ]] || fail "Ennui did not produce an ENCL image"
if uses_tool ennui opt || uses_tool ennui llc; then fail "Ennui invoked LLVM code generation"; fi
mv "$work/hosted.source" "$work/main.meh"
# An explicit LLVM request still validates its toolchain.
if MEH_BACKEND=llvm MEH_LLVM_PREFIX="$work/missing" "$compiler" build "$work/main.meh" -T linux/arm64 --stdlib "$stdlib" > "$work/llvm-missing.log" 2>&1; then
	fail "Explicit Linux/arm64 LLVM selection bypassed tool validation"
fi
grep -q "missing or rejected opt" "$work/llvm-missing.log" || fail "Linux/arm64 did not honour explicit LLVM selection"
MEH_BACKEND= MEH_BACKEND_OBJECT_ONLY=1 MEH_LLVM_PREFIX="$work/missing" build without-opt --force
native_object without-opt || fail "direct object build required opt"
for selector in darwin-arm64 unknown; do
	if MEH_BACKEND=$selector "$compiler" build "$work/main.meh" -o "$work/invalid" --stdlib "$stdlib" > "$work/invalid-$selector.log" 2>&1; then
		fail "accepted invalid selector $selector"
	fi
done
grep -q "now select direct code generation automatically" "$work/invalid-darwin-arm64.log" || fail "obsolete selector diagnostic missing"
grep -q "unknown MEH_BACKEND" "$work/invalid-unknown.log" || fail "unknown selector diagnostic missing"
printf "backend selection: target defaults, LLVM override, cache isolation and diagnostics passed\n"

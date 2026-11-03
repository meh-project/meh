#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: forward_constants_test.sh COMPILER}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
tmp=$(mktemp -d /tmp/meh-forward-constants.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Forward constant artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
export MEH_CACHE_DIR="$tmp/cache"
fixture="$root/tests/toolchain/fixtures/forward_constants/main.meh"
"$compiler" check "$fixture" --stdlib "$root/stdlib"
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/expected-leaks"
for backend in '' llvm; do
	MEH_BACKEND="$backend" "$compiler" build "$fixture" --stdlib "$root/stdlib" --runtime full --static-runtime --static-stdlib -o "$tmp/check" --force
	MEH_LEAK=1 MEHPROCS=1 "$tmp/check" > "$tmp/actual" 2> "$tmp/leaks"
	grep -qx 'forward constants passed' "$tmp/actual"; cmp "$tmp/expected-leaks" "$tmp/leaks"
	MEH_BACKEND="$backend" "$compiler" build "$root/tests/lang/constant_temporary_lifetimes.meh" --stdlib "$root/stdlib" --runtime full --static-runtime --static-stdlib -o "$tmp/lifetimes" --force
	MEH_LEAK=1 MEHPROCS=1 "$tmp/lifetimes" > "$tmp/actual" 2> "$tmp/leaks"
	grep -qx 'constant temporary lifetimes passed' "$tmp/actual"; cmp "$tmp/expected-leaks" "$tmp/leaks"
	MEH_BACKEND="$backend" "$compiler" build "$root/tests/lang/constant_expression_depth.meh" --stdlib "$root/stdlib" --static-runtime --static-stdlib -o "$tmp/depth" --force
	"$tmp/depth"
	MEH_BACKEND="$backend" "$compiler" test "$root/tests/toolchain/constpkg/main.meh" --stdlib "$root/stdlib" --static-runtime --static-stdlib --workers 1 --timeout 30
done
cat > "$tmp/cycle.meh" <<'MEH'
// Both typed initialisers must wait for their dependencies.
const CycleOne:int64 = CycleTwo + 1
const CycleTwo:int64 = CycleOne + 1
fn main() {}
MEH
cat > "$tmp/self.meh" <<'MEH'
// An inferred self-reference is also cyclic.
const SelfCycle = SelfCycle + 1
fn main() {}
MEH
cat > "$tmp/invalid.meh" <<'MEH'
// Invalid initialisers must be diagnosed once, with their own location.
const Bad = true * 2
const Waiting = Bad + 1
fn main() {}
MEH
mkdir -p "$tmp/imported/broken"
cat > "$tmp/imported/main.meh" <<'MEH'
@inc ./broken
fn main() {}
MEH
cat > "$tmp/imported/broken/broken.meh" <<'MEH'
@mod broken
const Wrong:int64 = "not numeric"
MEH
reject() {
	if "$compiler" check "$1" --stdlib "$root/stdlib" > "$tmp/rejected" 2>&1; then echo "accepted $1" >&2; exit 1; fi
	grep -Fq "$2" "$tmp/rejected" || { cat "$tmp/rejected" >&2; exit 1; }
	grep -Fq "$3:2:1: error:" "$tmp/rejected" || { cat "$tmp/rejected" >&2; exit 1; }
}
reject "$tmp/cycle.meh" 'has unresolved or cyclic dependencies' "$tmp/cycle.meh"
grep -Fq "$tmp/cycle.meh:3:1: error:" "$tmp/rejected"
reject "$tmp/self.meh" 'has unresolved or cyclic dependencies' "$tmp/self.meh"
reject "$tmp/invalid.meh" 'arithmetic operators require numeric operands' "$tmp/invalid.meh"
test "$(grep -c 'arithmetic operators require numeric operands' "$tmp/rejected")" = 1
reject "$tmp/imported/main.meh" 'cannot initialise constant' "$tmp/imported/broken/broken.meh"
for typ in Box '[]int64' 'map[string]int64' 'set[int64]' 'chan[int64]' error; do
	printf 'class Box {}\nconst Missing:%s\nfn main() {}\n' "$typ" > "$tmp/missing.meh"
	reject "$tmp/missing.meh" "constant 'Missing' requires an explicit value for type" "$tmp/missing.meh"
done
printf 'Forward constants: file/module dependencies, aggregates, cycles and diagnostic locations pass\n'

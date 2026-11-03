#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:-${MEH:-${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/mehc}}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-frame-roots.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

fail()
{
	echo "frame_root_homes: $*" >&2
	exit 1
}

[ -x "$compiler" ] || fail "compiler not found: $compiler"
llvm_opt=${LLVM_OPT:-}
if [ -z "$llvm_opt" ]; then
	for candidate in "$(command -v opt 2>/dev/null || true)" \
		/opt/homebrew/opt/llvm/bin/opt \
		/opt/homebrew/opt/llvm@23/bin/opt \
		/usr/local/opt/llvm/bin/opt \
		/usr/lib/llvm-23/bin/opt
	do
		if [ -x "$candidate" ]; then llvm_opt=$candidate; break; fi
	done
fi
[ -x "$llvm_opt" ] || fail "LLVM opt not found"

fixture="$root/tests/concurrency/frame_root_homes.meh"
MEH_CACHE_DIR="$tmp/ir-cache" "$compiler" emit-ir "$fixture" \
	--stdlib "$root/stdlib" --runtime full -O none -o "$tmp/homes.ll" --force >/dev/null \
	|| fail "could not emit fixture IR"
"$llvm_opt" -passes=verify -disable-output "$tmp/homes.ll" \
	|| fail "fixture IR failed LLVM verification"
grep -Eq 'call i64 @f[0-9]+\(\)' "$tmp/homes.ll" \
	|| fail "home accesses do not resolve the current root record"
if grep -q 'coroRootsHome\|meh.root.home' "$tmp/homes.ll"; then
	fail "obsolete root-home helper remains in generated IR"
fi
grep -q 'ptrtoint ptr %vroots_' "$tmp/homes.ll" \
	|| fail "root records do not store frame-relative offsets"
grep -q 'getelementptr i8, ptr .* i64 %' "$tmp/homes.ll" \
	|| fail "fixture IR does not reconstruct home addresses"

for optimisation in none balanced
do
	binary="$tmp/homes-$optimisation"
	MEH_CACHE_DIR="$tmp/cache-$optimisation" "$compiler" build "$fixture" \
		--stdlib "$root/stdlib" --runtime full -O "$optimisation" -o "$binary" --force >/dev/null \
		|| fail "could not build at -O $optimisation"
	for workers in 1 4
	do
		if ! MEHPROCS=$workers perl -e 'alarm 30; exec @ARGV' "$binary" \
			>"$tmp/$optimisation-$workers.out" 2>&1; then
			cat "$tmp/$optimisation-$workers.out" >&2
			fail "fixture failed at -O $optimisation with MEHPROCS=$workers"
		fi
		grep -q '^frame-root homes ok$' "$tmp/$optimisation-$workers.out" \
			|| fail "fixture produced unexpected output at -O $optimisation with MEHPROCS=$workers"
	done
done

echo "frame-root homes: ok"

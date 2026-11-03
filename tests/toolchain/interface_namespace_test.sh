#!/bin/sh
# Local and imported interfaces with the same short name retain their identity.
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:-${MEH:-$root/mehc/mehc}}
work=$(mktemp -d "${TMPDIR:-/tmp}/meh-interface-namespace.XXXXXX")
trap 'rm -rf "$work"' EXIT HUP INT TERM
cp -R "$root/tests/toolchain/fixtures/interface_namespace/." "$work/"
touch "$work/mehkfile"
cat > "$work/mismatch.meh" <<'MEH'
@inc ./left
@inc ./right
fn accept(value:left.Reader) {}
fn main() { accept(right.Make()) }
MEH
for owner in left right; do
cat > "$work/private-$owner.meh" <<MEH
@inc ./left
@inc ./right
fn forbidden(value:$owner.hiddenReader) {}
fn main() {}
MEH
done
cat > "$work/test.meh" <<'MEH'
@inc test
@inc ./left
@testinc ./right
fn testPrivateInterface(t:test.Tester)
{
	value:right.hiddenReader = new right.RightReader
	t.equalStr(value.read(), "right", "private interface through testinc")
}
MEH
export CC="$work/no-c-compiler" CXX="$work/no-cxx-compiler"
printf 'interface namespaces ok\n' > "$work/expected"
for backend in native llvm; do
	selection=
	[ "$backend" != llvm ] || selection=llvm
	MEH_BACKEND="$selection" MEH_CACHE_DIR="$work/cache" "$compiler" build "$work/main.meh" \
		--stdlib "$root/stdlib" --runtime full --static-runtime --static-stdlib \
		-o "$work/$backend" >"$work/build-$backend.log" 2>&1 \
		|| { cat "$work/build-$backend.log" >&2; exit 1; }
	MEH_LEAK=1 perl -e 'alarm 10; exec @ARGV' "$work/$backend" \
		>"$work/$backend.out" 2>"$work/$backend.err" \
		|| { cat "$work/$backend.out" "$work/$backend.err" >&2; exit 1; }
	cmp "$work/expected" "$work/$backend.out"
	grep -q '^meh leak report: 0 object(s) never freed' "$work/$backend.err" \
		|| { cat "$work/$backend.err" >&2; exit 1; }
	MEH_BACKEND="$selection" MEH_CACHE_DIR="$work/cache" "$compiler" test "$work/test.meh" \
		--stdlib "$root/stdlib" --runtime full --static-runtime --static-stdlib \
		>"$work/test-$backend.log" 2>&1 \
		|| { cat "$work/test-$backend.log" >&2; exit 1; }
	grep -q '^ok testPrivateInterface' "$work/test-$backend.log"
done
for mode in mismatch private-left private-right; do
	if MEH_CACHE_DIR="$work/cache" "$compiler" check "$work/$mode.meh" --stdlib "$root/stdlib" \
		>"$work/$mode.log" 2>&1; then
		echo "interface namespace: $mode was accepted" >&2; exit 1
	fi
	if [ "$mode" = mismatch ]; then pattern='argument 1'; else pattern='private type'; fi
	grep -q "$pattern" "$work/$mode.log" || { cat "$work/$mode.log" >&2; exit 1; }
done
echo 'interface namespaces: native/LLVM identity, dispatch, privacy and mismatch checks passed'

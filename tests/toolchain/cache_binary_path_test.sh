#!/bin/sh
set -eu
export MEH_BACKEND=llvm

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
seed=${MEH_STAGE1:-${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/build/standalone-v0/mehc}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-cache-path.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

fail()
{
	echo "cache_binary_path_test: $*" >&2
	exit 1
}

[ -x "$seed" ] || fail "stage1 compiler not found: $seed"

mkdir -p "$tmp/checkout/bin" "$tmp/checkout/stdlib" \
	"$tmp/installed/bin" "$tmp/installed/stdlib"
cp -p "$seed" "$tmp/checkout/bin/mehc"
cp -p "$seed" "$tmp/installed/bin/mehc"
cp -R "$root/stdlib/." "$tmp/checkout/stdlib/"
cp -R "$root/stdlib/." "$tmp/installed/stdlib/"

MEH_RUNTIME="${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/v0/runtime/meh_runtime.cpp" \
	MEH_CACHE_DIR="$tmp/stage2-cache" "$seed" build "$root/mehc" \
	--stdlib "$root/stdlib" -o "$tmp/stage2" --force >"$tmp/stage2.log" 2>&1 || {
	cat "$tmp/stage2.log" >&2
	fail "could not build stage2"
}
cp -p "$tmp/stage2" "$tmp/checkout/bin/mehc"
cp -p "$tmp/stage2" "$tmp/installed/bin/mehc"

MEH_CACHE_DIR="$tmp/ir-cache" "$tmp/installed/bin/mehc" \
	emit-ir --stdlib "$tmp/installed/stdlib" "$root/tests/toolchain/print_ansi.meh" \
	-o "$tmp/print-ansi.ll" --force >"$tmp/emit.log" 2>&1 || {
	cat "$tmp/emit.log" >&2
	fail "relocated standard-library IR emission failed"
}
[ "$(grep -c '^define internal ptr @mehfn.fmtRender(' "$tmp/print-ansi.ll")" -eq 1 ] \
	|| fail "relocated runtime did not define fmtRender exactly once"
grep -q 'call ptr @mehfn.fmtRender(' "$tmp/print-ansi.ll" \
	|| fail "relocated print lowering did not use fmtRender"

(
	cd "$tmp"
	env -u MEH_RUNTIME -u MEH_RUNTIME_LIB \
	MEH_CACHE_DIR="$tmp/cache" "$tmp/checkout/bin/mehc" \
		build --stdlib "$tmp/checkout/stdlib" "$root/tests/toolchain/print_ansi.meh" -o "$tmp/app" --force
) >"$tmp/first.log" 2>&1 || {
	cat "$tmp/first.log" >&2
	fail "checkout-like build failed"
}

(
	cd "$tmp"
	env -u MEH_RUNTIME -u MEH_RUNTIME_LIB \
	MEH_CACHE_DIR="$tmp/cache" "$tmp/installed/bin/mehc" \
		build --stdlib "$tmp/installed/stdlib" "$root/tests/toolchain/print_ansi.meh" -o "$tmp/app"
) >"$tmp/cached.log" 2>&1 || {
	cat "$tmp/cached.log" >&2
	fail "installed-like cached build failed"
}
grep -q 'up to date (cached)' "$tmp/cached.log" || fail "path-independent cache was not used"
if grep -Eq 'generating LLVM IR|emitting native object|linking' "$tmp/cached.log"; then
	fail "cached build recompiled"
fi

chmod a-x "$tmp/app"
(
	cd "$tmp"
	env -u MEH_RUNTIME -u MEH_RUNTIME_LIB \
	MEH_CACHE_DIR="$tmp/cache" "$tmp/installed/bin/mehc" \
		build --stdlib "$tmp/installed/stdlib" "$root/tests/toolchain/print_ansi.meh" -o "$tmp/app"
) >"$tmp/mode.log" 2>&1 || {
	cat "$tmp/mode.log" >&2
	fail "cached mode restoration failed"
}
grep -q 'up to date (cached)' "$tmp/mode.log" || fail "mode check did not use the cache"
[ -x "$tmp/app" ] || fail "cached binary is not executable"

printf '\n// cache binary path regression\n' >>"$tmp/installed/stdlib/mehk/mehk.meh"
(
	cd "$tmp"
	env -u MEH_RUNTIME -u MEH_RUNTIME_LIB \
	MEH_CACHE_DIR="$tmp/cache" "$tmp/installed/bin/mehc" \
		build --stdlib "$tmp/installed/stdlib" "$root/tests/toolchain/print_ansi.meh" -o "$tmp/app"
) >"$tmp/miss.log" 2>&1 || {
	cat "$tmp/miss.log" >&2
	fail "changed standard-library build failed"
}
if grep -q 'up to date (cached)' "$tmp/miss.log"; then
	fail "changed standard-library content incorrectly hit the cache"
fi
grep -q 'generating LLVM IR' "$tmp/miss.log" || fail "changed standard-library content did not rebuild"

echo "cache binary path independence: ok"

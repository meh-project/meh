#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
seed=${1:-${MEH_STAGE1:-${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/build/standalone-v0/mehc}}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-stdlib-bootstrap.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

fail()
{
	echo "stdlib_bootstrap_test: $*" >&2
	exit 1
}

[ -x "$seed" ] || fail "stage1 compiler not found: $seed"

mkdir -p "$tmp/source" "$tmp/work" "$tmp/cache"
printf '%s\n' '@inc embed' 'fn main() { println(embed.Overlay(".").Source(".")) }' >"$tmp/source/main.meh"

# A stage2 compiler can be bootstrapped from outside the checkout when its
# standard library is supplied explicitly.
if ! (cd "$tmp/work" && MEH_RUNTIME="${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/v0/runtime/meh_runtime.cpp" \
	MEH_CACHE_DIR="$tmp/cache" "$seed" build "$root/mehc" \
	--stdlib "$root/stdlib" -o "$tmp/stage2" --force) >"$tmp/bootstrap.log" 2>&1; then
	cat "$tmp/bootstrap.log" >&2
	fail "could not bootstrap stage2 with --stdlib"
fi
[ -x "$tmp/stage2" ] || fail "stage2 compiler was not produced"

if ! (cd "$tmp/work" && MEH_CACHE_DIR="$tmp/cache" \
	"$tmp/stage2" check --stdlib "$root/stdlib" "$tmp/source/main.meh") \
	>/dev/null 2>"$tmp/check.log"; then
	cat "$tmp/check.log" >&2
	fail "stage2 could not use an explicit external stdlib"
fi

# A missing standard library names the supported ways to provide one.
if (cd "$tmp/work" && env -u MEH_RUNTIME -u MEH_RUNTIME_LIB \
	MEH_CACHE_DIR="$tmp/missing-cache" "$tmp/stage2" check "$tmp/source/main.meh") \
	>"$tmp/missing.out" 2>"$tmp/missing.log"; then
	fail "missing stdlib was accepted without an explicit stdlib"
fi
grep -Fq -- '--stdlib' "$tmp/missing.log" || fail "missing stdlib error omitted --stdlib"
grep -Fq '/usr/local/lib' "$tmp/missing.log" || fail "missing stdlib error omitted installation location"

echo "stdlib_bootstrap_test: ok"

#!/bin/sh
set -eu

seed=$1
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-env.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

fail()
{
	echo "env tests: $*" >&2
	exit 1
}

[ -x "$seed" ] || fail "compiler not found: $seed"

for backend in '' llvm; do
	MEH_BACKEND="$backend" MEH_CACHE_DIR="$tmp/cache" "$seed" build \
		--stdlib "$root/stdlib" --runtime full --static-runtime --static-stdlib \
		"$root/tests/toolchain/env.meh" -o "$tmp/env-test" --opt=none > "$tmp/build.log" 2>&1 || {
		cat "$tmp/build.log" >&2; fail "could not build env suite"
	}
	MEH_LEAK=1 "$tmp/env-test" -q > "$tmp/run.log" 2>&1 || { cat "$tmp/run.log" >&2; fail "env suite failed"; }
	grep -q '^meh leak report: 0 object(s) never freed' "$tmp/run.log" || { cat "$tmp/run.log" >&2; fail "environment state leaked at shutdown"; }
	cat "$tmp/run.log"
done

echo "env tests: ok"

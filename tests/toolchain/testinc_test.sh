#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
seed=${1:-${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/build/standalone-v0/mehc}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-testinc.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

fail()
{
	echo "testinc: $*" >&2
	exit 1
}

[ -x "$seed" ] || fail "stage 1 compiler not found"
MEH_RUNTIME="${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/v0/runtime/meh_runtime.cpp" \
	MEH_CACHE_DIR="$tmp/bootstrap-cache" "$seed" build "$root/mehc" \
		--stdlib "$root/stdlib" -o "$tmp/mehc" --force --opt=none >/dev/null || \
	fail "could not build self-hosted compiler"

fixture=$root/tests/toolchain/fixtures/testinc
MEH_CACHE_DIR="$tmp/cache" "$tmp/mehc" test -O none "$fixture/allowed.meh" \
	>"$tmp/allowed.log" 2>&1 || { cat "$tmp/allowed.log" >&2; fail "test import failed"; }
grep -q '^ok testPrivateModuleAccess' "$tmp/allowed.log" || fail "private test did not run"

if MEH_CACHE_DIR="$tmp/cache" "$tmp/mehc" test "$fixture/ordinary.meh" >"$tmp/ordinary.log" 2>&1
then
	fail "ordinary import accessed a private function"
fi
grep -q 'lowercase functions are private to their module' "$tmp/ordinary.log" || {
	cat "$tmp/ordinary.log" >&2
	fail "ordinary import reported the wrong diagnostic"
}

for command in check build emit-ir
do
	if MEH_CACHE_DIR="$tmp/cache" "$tmp/mehc" "$command" "$fixture/rejected.meh" >"$tmp/$command.log" 2>&1
	then
		fail "$command accepted @testinc"
	fi
	grep -q '@testinc is only available to mehc test' "$tmp/$command.log" || {
		cat "$tmp/$command.log" >&2
		fail "$command reported the wrong @testinc diagnostic"
	}
done

echo "testinc: ok"

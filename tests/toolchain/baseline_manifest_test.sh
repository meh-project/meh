#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:-${MEH_STAGE1:-${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/build/standalone-v0/mehc}}
manifest=$root/tests/baseline/manifest.txt
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-baseline.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

fail()
{
	echo "baseline manifest: $*" >&2
	exit 1
}

[ -x "$compiler" ] || fail "stage1 compiler not found: $compiler"
[ -s "$manifest" ] || fail "manifest is empty"

while IFS= read -r fixture
do
	case "$fixture" in ''|'#'*) continue ;; esac
	path=$root/$fixture
	[ -f "$path" ] || fail "missing fixture: $fixture"
	case "$fixture" in
	tests/reject/*)
		if  MEH_RUNTIME="${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/v0/runtime/meh_runtime.cpp" \
			MEH_CACHE_DIR="$tmp/cache" "$compiler" check "$path" --stdlib "$root/stdlib" >"$tmp/out" 2>&1
		then
			fail "accepted rejection fixture: $fixture"
		fi
		;;
	*)
		MEH_RUNTIME="${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/v0/runtime/meh_runtime.cpp" \
			MEH_CACHE_DIR="$tmp/cache" "$compiler" check "$path" --stdlib "$root/stdlib" >"$tmp/out" 2>&1 \
			|| { cat "$tmp/out" >&2; fail "could not check: $fixture"; }
		;;
	esac
done < "$manifest"

echo "baseline manifest: ok"

#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
seed=${1:-${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/build/standalone-v0/mehc}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-semantic-modes.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

fail()
{
	echo "semantic_modes: $*" >&2
	exit 1
}

[ -x "$seed" ] || fail "stage 1 compiler not found"
compiler=$seed
if ! "$seed" plan --help >/dev/null 2>&1; then
	MEH_RUNTIME="${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/v0/runtime/meh_runtime.cpp" \
		MEH_CACHE_DIR="$tmp/cache" "$seed" build "$root/mehc" --stdlib "$root/stdlib" -o "$tmp/mehc" --force \
		>/dev/null || fail "could not build stage 2 compiler"
	compiler="$tmp/mehc"
fi

for mode in none debug balanced speed size aggressive
do
	"$compiler" plan --opt="$mode" "$root" --json | \
		grep -q '"optimisation":{"value":"'"$mode"'"' || fail "--opt=$mode was not resolved"
	"$compiler" plan -O "$mode" "$root" --json | \
		grep -q '"optimisation":{"value":"'"$mode"'"' || fail "-O $mode was not resolved"
done

for legacy in '-O0' '-O1' '-O2' '-O3' '-Os' '--opt=0' '--opt=1' '--opt=2' '--opt=3' '--opt=s' '-g' '--asan' '--ubsan' '--race'
do
	if "$compiler" plan "$legacy" "$root" --json >/dev/null 2>&1
	then
		fail "legacy switch $legacy was accepted"
	fi
done

"$compiler" emit-ir "$root/tests/toolchain/os_progname.meh" \
	--debug-info -o "$tmp/debug.ll" --force >/dev/null || fail "could not emit debug IR"
grep -q '!DICompileUnit' "$tmp/debug.ll" || fail "debug IR lacks a compile unit"
grep -q '!DILocation' "$tmp/debug.ll" || fail "debug IR lacks locations"

echo "semantic modes: ok"

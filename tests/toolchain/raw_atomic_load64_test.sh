#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${MEH_STAGE1:-${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/build/standalone-v0/mehc}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-raw-atomic-load64.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

fail()
{
	echo "raw atomic load64: $*" >&2
	exit 1
}

[ -x "$compiler" ] || fail "stage1 compiler not found: $compiler"

MEH_RUNTIME="${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/v0/runtime/meh_runtime.cpp" \
	MEH_CACHE_DIR="$tmp/cache" "$compiler" build \
	--stdlib "$root/stdlib" "$root/tests/toolchain/raw_atomic_load64.meh" -o "$tmp/fixture" --force \
	>/dev/null || fail "could not build fixture"
"$tmp/fixture" || fail "fixture returned failure"

MEH_RUNTIME="${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/v0/runtime/meh_runtime.cpp" \
	MEH_CACHE_DIR="$tmp/ir-cache" "$compiler" emit-ir \
	--stdlib "$root/stdlib" "$root/tests/toolchain/raw_atomic_load64.meh" -T macos/arm64 \
	-o "$tmp/fixture.ll" --force >/dev/null || fail "could not emit IR"
grep -q 'load atomic i64, ptr .* monotonic, align 8' "$tmp/fixture.ll" \
	|| fail "IR lacks a monotonic 64-bit atomic load"

if  MEH_RUNTIME="${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/v0/runtime/meh_runtime.cpp" \
	"$compiler" check --stdlib "$root/stdlib" "$root/tests/reject/raw_atomic_load64_arity.meh" \
	>"$tmp/reject.out" 2>"$tmp/reject.err"; then
	fail "accepted rawAtomicLoad64 with two arguments"
fi
grep -q 'rawAtomicLoad64() accepts one address' "$tmp/reject.err" \
	|| fail "arity rejection lacked its diagnostic"

if  MEH_RUNTIME="${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/v0/runtime/meh_runtime.cpp" \
	"$compiler" check --stdlib "$root/stdlib" "$root/tests/reject/raw_atomic_load64_type.meh" \
	>"$tmp/reject.out" 2>"$tmp/reject.err"; then
	fail "accepted rawAtomicLoad64 with a string address"
fi
grep -q 'rawAtomicLoad64() requires a uint64 address' "$tmp/reject.err" \
	|| fail "type rejection lacked its diagnostic"

echo "raw atomic load64: ok"

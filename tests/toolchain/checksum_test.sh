#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:-${MEH_STAGE1:-${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/build/standalone-v0/mehc}}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-checksum.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

fail()
{
	echo "checksum: $*" >&2
	exit 1
}

[ -x "$compiler" ] || fail "compiler not found: $compiler"

MEH_CACHE_DIR="$tmp/cache" MEH_RUNTIME="${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/v0/runtime/meh_runtime.cpp" \
	"$compiler" build "$root/tests/toolchain/checksum.meh" -o "$tmp/checksum" --force \
	--stdlib "$root/stdlib" \
	>"$tmp/build.log" 2>&1 || { cat "$tmp/build.log" >&2; fail "fixture did not build"; }
"$tmp/checksum" | grep -qx 'checksum ok' || fail "fixture failed"

llvm_opt=${LLVM_OPT:-$(command -v opt 2>/dev/null || true)}
[ -x "$llvm_opt" ] || fail "LLVM opt not found"

emit_ir()
{
	target=$1
	file="$tmp/$(printf '%s' "$target" | tr / -).ll"
	MEH_CACHE_DIR="$tmp/cache-$target" MEH_RUNTIME="${MEH_BOOTSTRAP_ROOT:-$root/../meh-bootstrap}/v0/runtime/meh_runtime.cpp" \
		"$compiler" emit-ir "$root/tests/toolchain/checksum.meh" -T "$target" \
			--stdlib "$root/stdlib" -o "$file" --force >/dev/null || fail "could not emit $target IR"
	"$llvm_opt" -passes=verify -disable-output "$file" || fail "$target IR failed verification"
	echo "$file"
}

portable=$(emit_ir linux/x86_64)
grep -q 'lshr i64' "$portable" || fail "portable CRC lowering missing"
if grep -q 'asm.*crc32[bxc]' "$portable"; then fail "portable target contains AArch64 CRC assembly"; fi

wasi=$(emit_ir wasi/wasm32)
grep -q 'lshr i64' "$wasi" || fail "WASI CRC lowering missing"

arm=$(emit_ir macos/arm64)
grep -q 'crc32b' "$arm" || fail "AArch64 CRC32 byte assembly missing"
grep -q 'crc32cb' "$arm" || fail "AArch64 CRC32C byte assembly missing"
grep -q 'crc32x' "$arm" || fail "AArch64 CRC32 word assembly missing"
grep -q 'crc32cx' "$arm" || fail "AArch64 CRC32C word assembly missing"

if "$compiler" check --stdlib "$root/stdlib" "$root/tests/reject/raw_crc32_arity.meh" >"$tmp/arity.log" 2>&1; then
	fail "accepted CRC primitive with invalid arity"
fi
grep -q 'rawCRC32Byte() accepts a CRC, a value and a polynomial' "$tmp/arity.log" \
	|| fail "CRC primitive arity diagnostic missing"

if "$compiler" check --stdlib "$root/stdlib" "$root/tests/reject/raw_crc32_type.meh" >"$tmp/type.log" 2>&1; then
	fail "accepted CRC primitive with invalid type"
fi
grep -q 'rawCRC32Word() requires numeric CRC, value and polynomial arguments' "$tmp/type.log" \
	|| fail "CRC primitive type diagnostic missing"

echo "checksum: ok"

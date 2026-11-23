#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:-${MEH_COMPILER:-${MEH_STAGE1:-$root/mehc/mehc}}}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-checksum.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

fail()
{
	echo "checksum: $*" >&2
	exit 1
}

[ -x "$compiler" ] || fail "compiler not found: $compiler"

MEH_CACHE_DIR="$tmp/cache" \
	"$compiler" build "$root/tests/toolchain/checksum.meh" -o "$tmp/checksum" --force \
	--stdlib "$root/stdlib" --static-runtime --static-stdlib \
	>"$tmp/build.log" 2>&1 || { cat "$tmp/build.log" >&2; fail "fixture did not build"; }
"$tmp/checksum" | grep -qx 'checksum ok' || fail "fixture failed"

llvm_opt=${LLVM_OPT:-$(command -v opt 2>/dev/null || true)}
[ -x "$llvm_opt" ] || fail "LLVM opt not found"

emit_ir()
{
	target=$1
	file="$tmp/$(printf '%s' "$target" | tr / -).ll"
	MEH_CACHE_DIR="$tmp/cache-$target" \
		"$compiler" emit-ir "$root/tests/toolchain/checksum.meh" -T "$target" \
			--stdlib "$root/stdlib" -o "$file" --force >/dev/null || fail "could not emit $target IR"
	"$llvm_opt" -passes=verify -disable-output "$file" || fail "$target IR failed verification"
	echo "$file"
}

wasi=$(emit_ir wasi/wasm32)
grep -q 'lshr i64' "$wasi" || fail "WASI CRC lowering missing"
if grep -q 'asm.*crc32[bxc]' "$wasi"; then fail "WASI contains AArch64 CRC assembly"; fi

if "$compiler" check --stdlib "$root/stdlib" "$root/tests/reject/raw_crc32_arity.meh" >"$tmp/arity.log" 2>&1; then
	fail "accepted CRC primitive with invalid arity"
fi
grep -q 'rawCRC32Byte() accepts a CRC, a value and a polynomial' "$tmp/arity.log" \
	|| fail "CRC primitive arity diagnostic missing"

if "$compiler" check --stdlib "$root/stdlib" "$root/tests/reject/raw_crc32_type.meh" >"$tmp/type.log" 2>&1; then
	fail "accepted CRC primitive with invalid type"
fi
grep -q 'rawCRC32Word() requires integer CRC, value and polynomial arguments' "$tmp/type.log" \
	|| fail "CRC primitive type diagnostic missing"

for primitive in rawCRC32Byte rawCRC32Word; do
	for position in 0 1 2; do
		crc='uint64(0)'; value='uint64(0)'; polynomial='uint64(0)'
		case "$position" in 0) crc=1.5;; 1) value=1.5;; 2) polynomial=1.5;; esac
		printf '@unsafe fn Bad() { %s(%s,%s,%s) }\n' "$primitive" "$crc" "$value" "$polynomial" > "$tmp/float.meh"
		if "$compiler" check --stdlib "$root/stdlib" "$tmp/float.meh" > "$tmp/float.log" 2>&1; then fail "accepted floating $primitive operand $position"; fi
		grep -Fq "$primitive() requires integer CRC, value and polynomial arguments" "$tmp/float.log" || fail 'missing integer CRC diagnostic'
	done
done

echo "checksum: ok"

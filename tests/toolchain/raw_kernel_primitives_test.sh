#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${MEH_COMPILER:-$root/mehc/mehc}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-raw-kernel.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

fail()
{
	echo "raw kernel primitives: $*" >&2
	exit 1
}

[ -x "$compiler" ] || fail "compiler not found: $compiler"

MEH_CACHE_DIR="$tmp/cache" "$compiler" emit-ir "$root/tests/toolchain/raw_kernel_primitives.meh" \
		--stdlib "$root/stdlib" -T macos/arm64 -o "$tmp/raw.ll" --force >/dev/null \
		|| fail "could not emit Arm64 IR"

for width in 8 16 32 64
do
	grep -q "load volatile i$width, ptr" "$tmp/raw.ll" \
		|| fail "IR lacks volatile $width-bit load"
	grep -q "store volatile i$width" "$tmp/raw.ll" \
		|| fail "IR lacks volatile $width-bit store"
done
grep -q 'load i16, ptr .* align 2' "$tmp/raw.ll" || fail "IR lacks naturally aligned 16-bit load"
grep -q 'store i16 .* align 2' "$tmp/raw.ll" || fail "IR lacks naturally aligned 16-bit store"
grep -q 'load volatile i8, ptr .* align 1' "$tmp/raw.ll" || fail "IR lacks naturally aligned volatile byte load"
grep -q 'load volatile i16, ptr .* align 2' "$tmp/raw.ll" || fail "IR lacks naturally aligned volatile halfword load"
grep -q 'store volatile i8 .* align 1' "$tmp/raw.ll" || fail "IR lacks naturally aligned volatile byte store"
grep -q 'store volatile i16 .* align 2' "$tmp/raw.ll" || fail "IR lacks naturally aligned volatile halfword store"
for instruction in 'dmb sy' 'dsb sy' 'isb'
do
	grep -q "asm sideeffect \"$instruction\", \"~{memory}\"" "$tmp/raw.ll" \
		|| fail "IR lacks $instruction barrier"
done

expect_reject()
{
	file=$1
	pattern=$2
	if "$compiler" check "$root/tests/reject/$file" --stdlib "$root/stdlib" >"$tmp/reject.out" 2>"$tmp/reject.err"; then
		fail "accepted $file"
	fi
	grep -q "$pattern" "$tmp/reject.err" || fail "$file lacked its diagnostic"
}

expect_reject raw_load16_arity.meh 'rawLoad16() accepts an address and an offset'
expect_reject raw_volatile_type.meh 'rawStoreVolatile16() requires a uint64 address'
if "$compiler" emit-ir "$root/tests/toolchain/fixtures/raw_barrier_x86.meh" --stdlib "$root/stdlib" \
		-T macos/x86_64 -o "$tmp/barrier.ll" --force >"$tmp/barrier.out" 2>"$tmp/barrier.err"; then
	fail "accepted rawDmb on x86-64"
fi
grep -q 'rawDmb() is only available on Arm64 targets' "$tmp/barrier.err" \
	|| fail "rawDmb x86-64 rejection lacked its diagnostic"

mkdir "$tmp/project"
printf '%s\n' '@inc ./module' >"$tmp/project/main.meh"
printf '%s\n' 'fn ProjectRaw()' '{' '    rawLoad16(0, 0)' '}' >"$tmp/project/module.meh"
if "$compiler" check "$tmp/project/main.meh" --stdlib "$root/stdlib" >"$tmp/project.out" 2>"$tmp/project.err"; then
	fail "accepted raw operation in a project-relative module"
fi
grep -q 'raw memory operations require an unsafe function' "$tmp/project.err" \
	|| fail "project-relative unsafe rejection lacked its diagnostic"

echo "raw kernel primitives: ok"

#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${MEH_COMPILER:-$root/mehc/mehc}
tmpd=$(mktemp -d)
trap 'rm -rf "$tmpd"' EXIT HUP INT TERM

fail()
{
	echo "minimal runtime: $*" >&2
	exit 1
}

find_tool()
{
	name=$1
	for candidate in "$(command -v "$name" 2>/dev/null || true)" \
		"/opt/homebrew/opt/llvm/bin/$name" \
		"/opt/homebrew/opt/llvm@23/bin/$name" \
		"/usr/local/opt/llvm/bin/$name" \
		"/usr/lib/llvm-23/bin/$name"
	do
		if [ -x "$candidate" ]; then
			echo "$candidate"
			return 0
		fi
	done
	fail "LLVM $name not found"
}

[ -x "$compiler" ] || fail "compiler not found: $compiler"
llvm_nm=$(find_tool llvm-nm)
llvm_objdump=$(find_tool llvm-objdump)
fixture="$root/tests/toolchain/fixtures/freestanding/minimal_objects.meh"
linker_script="$root/tests/toolchain/fixtures/freestanding/kernel_minimal.ld"

MEH_CACHE_DIR="$tmpd/cache" "$compiler" emit-ir "$fixture" --stdlib "$root/stdlib" \
	--freestanding -T none/arm64 --runtime minimal --linker-script "$linker_script" \
	-o "$tmpd/minimal.ll" --force >/dev/null \
	|| fail "could not emit minimal object IR"
grep -q 'call i64 @mehfn.classAlloc' "$tmpd/minimal.ll" || fail "class allocation lowering missing"
grep -q 'call void @mehfn.retain' "$tmpd/minimal.ll" || fail "class retain lowering missing"
grep -q 'call void @mehfn.release' "$tmpd/minimal.ll" || fail "class release lowering missing"
grep -q '@Counter_dealloc' "$tmpd/minimal.ll" || fail "class deallocator lowering missing"
grep -q '@Point_dealloc' "$tmpd/minimal.ll" || fail "plain struct deallocator lowering missing"
if grep -q 'mehfn.weak' "$tmpd/minimal.ll"; then
	fail "minimal object IR depends on weak-reference hooks"
fi

MEH_CACHE_DIR="$tmpd/build-cache" "$compiler" build "$fixture" --stdlib "$root/stdlib" \
	--freestanding -T none/arm64 --runtime minimal --linker-script "$linker_script" \
	-o "$tmpd/minimal" --force >/dev/null \
	|| fail "could not link minimal object fixture"
[ -z "$("$llvm_nm" --undefined-only "$tmpd/minimal.elf")" ] \
	|| fail "minimal object ELF has undefined symbols"
"$llvm_objdump" -d "$tmpd/minimal.elf" >"$tmpd/minimal.dis"
grep -q 'ldaxr' "$tmpd/minimal.dis" || fail "minimal runtime retain/release is not atomic"
grep -q 'stlxr' "$tmpd/minimal.dis" || fail "minimal runtime retain/release lacks atomic stores"

expect_reject()
{
	file=$1
	pattern=$2
	if "$compiler" emit-ir "$root/tests/toolchain/fixtures/freestanding/$file" --stdlib "$root/stdlib" \
		--freestanding -T none/arm64 --runtime minimal --linker-script "$linker_script" \
		-o "$tmpd/reject.ll" --force >"$tmpd/reject.out" 2>"$tmpd/reject.err"; then
		fail "accepted $file"
	fi
	grep -q "$pattern" "$tmpd/reject.out" "$tmpd/reject.err" || fail "$file lacked its diagnostic"
}

expect_reject minimal_weak_field.meh 'minimal freestanding runtime does not support weak references'
expect_reject minimal_managed_field.meh 'minimal freestanding runtime supports only data-only class and struct fields'

echo "minimal runtime: ok"

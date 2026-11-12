#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${MEH_COMPILER:-$root/mehc/mehc}
tmpd=$(mktemp -d "${TMPDIR:-/tmp}/meh-minimal-runtime.XXXXXX")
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

scope=${1:-all}
case "$scope" in all|arithmetic) ;; *) fail 'usage: minimal_runtime_test.sh [all|arithmetic]';; esac

[ -x "$compiler" ] || fail "compiler not found: $compiler"
llvm_nm=$(find_tool llvm-nm)
llvm_opt=$(find_tool opt)
llvm_llc=$(find_tool llc)
check_arithmetic_ir()
{
	# Both freestanding providers must resolve checked arithmetic diagnostics.
	# Include expressions and stores; verify IR before attempting the link.
	cat > "$tmpd/division.meh" <<-'MEH'
	@asm none/arm64 "start.S"
	fn Constant(a:int64) int64 { ret a / 3 }
	fn Dynamic(a:int64,b:int64) int64 { ret a / b }
	fn Compound(a:int64,b:int64) int64 { a %= b; ret a }
	fn KernelMain() { _ = Dynamic(27,3); for {} }
	MEH
	cp "$root/tests/toolchain/fixtures/freestanding/start.S" "$tmpd/start.S"
	for mode in basic minimal; do
	MEH_CACHE_DIR="$tmpd/cache" MEH_BACKEND=llvm "$compiler" emit-ir "$tmpd/division.meh" --stdlib "$root/stdlib" \
		--freestanding -T none/arm64 --runtime "$mode" -o "$tmpd/division.ll" --force >/dev/null \
		|| fail "could not emit checked division IR"
	"$llvm_opt" --passes=verify -disable-output "$tmpd/division.ll" \
		|| fail "checked division IR failed independent verification"
	"$llvm_llc" -filetype=obj "$tmpd/division.ll" -o "$tmpd/division.o" \
		|| fail "could not emit checked division object"
	"$llvm_nm" --undefined-only "$tmpd/division.o" | grep -q 'mehfn.divZero' \
		|| fail "dynamic division lost its runtime diagnostic hook"
	MEH_CACHE_DIR="$tmpd/cache" MEH_BACKEND=llvm "$compiler" build "$tmpd/division.meh" --stdlib "$root/stdlib" \
		--freestanding -T none/arm64 --runtime "$mode" --linker-script "$root/tests/toolchain/fixtures/freestanding/kernel_minimal.ld" \
		-o "$tmpd/division" --force >/dev/null || fail "could not link $mode division diagnostics"
	[ -z "$("$llvm_nm" --undefined-only "$tmpd/division.elf")" ] || fail "$mode division ELF has undefined symbols"
	echo "$mode arithmetic IR and diagnostic linkage: ok"
	done
}

check_arithmetic_ir
if [ "$scope" = arithmetic ]; then exit 0; fi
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
"$llvm_opt" --passes=verify -disable-output "$tmpd/minimal.ll" \
	|| fail "minimal object IR failed independent verification"
if grep -q 'mehfn.weak' "$tmpd/minimal.ll"; then
	fail "minimal object IR depends on weak-reference hooks"
fi


MEH_CACHE_DIR="$tmpd/build-cache" "$compiler" build "$fixture" --stdlib "$root/stdlib" \
	--freestanding -T none/arm64 --runtime minimal --linker-script "$linker_script" \
	-o "$tmpd/minimal" --force >/dev/null \
	|| fail "could not link minimal object fixture"
[ -z "$("$llvm_nm" --undefined-only "$tmpd/minimal.elf")" ] \
	|| fail "minimal object ELF has undefined symbols"
for symbol in divZero nilDeref; do
	"$llvm_nm" --defined-only "$tmpd/minimal.elf" | grep -q "mehfn.$symbol" \
		|| fail "minimal runtime lacks $symbol diagnostic"
done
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

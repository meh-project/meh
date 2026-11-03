#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${MEH_COMPILER:-${1:-"$root/mehc/mehc"}}
tmpd=$(mktemp -d)
trap 'rm -rf "$tmpd"' EXIT HUP INT TERM

fail()
{
	echo "freestanding_elf_test: $*" >&2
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
llvm_readelf=$(find_tool llvm-readelf)
llvm_nm=$(find_tool llvm-nm)
llvm_objcopy=$(find_tool llvm-objcopy)
fixture="$root/tests/toolchain/fixtures/freestanding"
stem="$tmpd/kernel"

build_kernel()
{
	mode=$1
	"$compiler" build "$fixture/kernel.meh" --stdlib "$root/stdlib" "$mode" \
		-T none/arm64 --linker-script "$fixture/kernel.ld" --format elf,raw \
		-o "$stem" --force >"$tmpd/build.log" 2>&1 || {
			sed -n '1,160p' "$tmpd/build.log" >&2
			fail "kernel build failed"
		}
}

build_kernel --freestanding
[ -s "$stem.elf" ] || fail "ELF output missing"
[ -s "$stem.img" ] || fail "raw output missing"

header=$($llvm_readelf -h "$stem.elf") || fail "could not inspect ELF header"
echo "$header" | grep -q 'Machine:.*AArch64' || fail "ELF machine is not AArch64"
echo "$header" | grep -q 'Entry point address:' || fail "ELF entry point is missing"
sections=$($llvm_readelf -S "$stem.elf") || fail "could not inspect ELF sections"
echo "$sections" | grep -q '[.]text' || fail ".text section is missing"
program=$($llvm_readelf -l "$stem.elf") || fail "could not inspect ELF program headers"
echo "$program" | grep -q 'INTERP' && fail "freestanding ELF has a dynamic loader"
echo "$program" | grep -q 'DYNAMIC' && fail "freestanding ELF has dynamic dependencies"
[ -z "$($llvm_nm --undefined-only "$stem.elf")" ] || fail "freestanding ELF has undefined symbols"
if "$llvm_nm" "$stem.elf" | grep -Eq 'libc|pthread'; then
	fail "freestanding ELF refers to libc or pthread"
fi

"$llvm_objcopy" -O binary "$stem.elf" "$tmpd/expected.img"
cmp "$stem.img" "$tmpd/expected.img" || fail "raw image was not derived from the ELF"

cp "$stem.elf" "$tmpd/first.elf"
cp "$stem.img" "$tmpd/first.img"
build_kernel --kernel
cmp "$stem.elf" "$tmpd/first.elf" || fail "ELF output is not deterministic"
cmp "$stem.img" "$tmpd/first.img" || fail "raw output is not deterministic"

minimal="$tmpd/minimal"
"$compiler" build "$fixture/kernel_facilities.meh" --stdlib "$root/stdlib" --freestanding \
	-T none/arm64 --linker-script "$fixture/kernel_minimal.ld" --runtime minimal \
	-o "$minimal" --force >"$tmpd/minimal.log" 2>&1 || {
	sed -n '1,160p' "$tmpd/minimal.log" >&2
	fail "minimal freestanding runtime build failed"
}
[ -s "$minimal.elf" ] || fail "minimal runtime ELF output missing"
[ -z "$("$llvm_nm" --undefined-only "$minimal.elf")" ] || fail "minimal runtime ELF has undefined symbols"
"$compiler" emit-ir "$fixture/kernel_facilities.meh" --stdlib "$root/stdlib" --freestanding \
	-T none/arm64 --linker-script "$fixture/kernel_minimal.ld" --runtime minimal \
	-o "$tmpd/facilities.ll" --force >/dev/null 2>&1 || fail "facility IR emission failed"
grep -q 'dc cvac' "$tmpd/facilities.ll" || fail "cache clean lowering missing"
grep -q 'mrs \$0, ctr_el0' "$tmpd/facilities.ll" || fail "cache-line discovery lowering missing"
grep -q 'section ".text.kernel" align 16' "$tmpd/facilities.ll" || fail "function placement lowering missing"
grep -q 'naked noreturn' "$tmpd/facilities.ll" || fail "naked noreturn lowering missing"

"$compiler" build "$fixture/kernel.meh" --stdlib "$root/stdlib" --freestanding \
	-T none/arm64 --linker-script "$fixture/kernel.ld" --format raw \
	-o "$tmpd/raw-only" --force >/dev/null 2>&1 || fail "raw-only build failed"
[ -s "$tmpd/raw-only.img" ] || fail "raw-only output missing"
[ ! -e "$tmpd/raw-only.elf" ] || fail "raw-only build emitted an ELF file"

expect_failure()
{
	pattern=$1
	shift
	if "$compiler" build "$fixture/kernel.meh" --stdlib "$root/stdlib" "$@" \
		-o "$tmpd/rejected" --force >"$tmpd/rejected.log" 2>&1; then
		fail "invalid build unexpectedly succeeded"
	fi
	grep -q "$pattern" "$tmpd/rejected.log" || {
		sed -n '1,120p' "$tmpd/rejected.log" >&2
		fail "diagnostic did not contain: $pattern"
	}
}

expect_failure 'require --linker-script' --freestanding -T none/arm64
expect_failure 'supports only target' --freestanding -T linux/arm64 --linker-script "$fixture/kernel.ld"

printf '%s\n' '@asm none/arm64 "start.S"' '' 'fn main()' '{' '}' >"$tmpd/main.meh"
cp "$fixture/start.S" "$tmpd/start.S"
if "$compiler" build "$tmpd/main.meh" --stdlib "$root/stdlib" --freestanding \
	-T none/arm64 --linker-script "$fixture/kernel.ld" -o "$tmpd/main" --force \
	>"$tmpd/main.log" 2>&1; then
	fail "fn main unexpectedly succeeded in freestanding mode"
fi
grep -q "'fn main' is not allowed" "$tmpd/main.log" || fail "missing fn main diagnostic"

printf '%s\n' '@asm none/arm64 "start.S"' '' 'println("not a kernel entry")' >"$tmpd/top-level.meh"
if "$compiler" build "$tmpd/top-level.meh" --stdlib "$root/stdlib" --freestanding \
	-T none/arm64 --linker-script "$fixture/kernel.ld" -o "$tmpd/top-level" --force \
	>"$tmpd/top-level.log" 2>&1; then
	fail "top-level statement unexpectedly succeeded"
fi
grep -q 'top-level statements are not allowed' "$tmpd/top-level.log" || fail "missing top-level diagnostic"

printf '%s\n' '@inc os' '' 'fn KernelMain()' '{' '}' >"$tmpd/hosted.meh"
if "$compiler" build "$tmpd/hosted.meh" --stdlib "$root/stdlib" --freestanding \
	-T none/arm64 --linker-script "$fixture/kernel.ld" -o "$tmpd/hosted" --force \
	>"$tmpd/hosted.log" 2>&1; then
	fail "hosted module unexpectedly succeeded in freestanding mode"
fi
grep -q 'requires a hosted operating system' "$tmpd/hosted.log" || fail "missing hosted-module diagnostic"

printf '%s\n' '@asm none/arm64 "bad.S"' '' 'fn KernelMain()' '{' '}' >"$tmpd/unresolved.meh"
printf '%s\n' '.text' '.global _start' '_start:' '    bl missing_symbol' >"$tmpd/bad.S"
if "$compiler" build "$tmpd/unresolved.meh" --stdlib "$root/stdlib" --freestanding \
	-T none/arm64 --linker-script "$fixture/kernel.ld" -o "$tmpd/unresolved" --force \
	>"$tmpd/unresolved.log" 2>&1; then
	fail "unresolved symbol unexpectedly succeeded"
fi
grep -q 'linking freestanding ELF failed' "$tmpd/unresolved.log" || fail "missing unresolved-symbol diagnostic"

echo "freestanding_elf_test: ok"

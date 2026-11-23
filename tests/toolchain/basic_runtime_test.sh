#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${MEH_COMPILER:-$root/mehc/mehc}
tmpd=$(mktemp -d "${TMPDIR:-/tmp}/meh-basic-runtime.XXXXXX")
trap 'rm -rf "$tmpd"' EXIT HUP INT TERM

fail()
{
	echo "basic runtime: $*" >&2
	exit 1
}

find_tool()
{
	for candidate in "$(command -v llvm-nm 2>/dev/null || true)" /opt/homebrew/opt/llvm/bin/llvm-nm /opt/homebrew/opt/llvm@23/bin/llvm-nm
	do
		if [ -x "$candidate" ]; then echo "$candidate"; return 0; fi
	done
	fail "llvm-nm not found"
}

llvm_nm=$(find_tool)
fixture="$root/tests/toolchain/fixtures/freestanding/basic_aggregates.meh"
linker_script="$root/tests/toolchain/fixtures/freestanding/kernel.ld"

MEH_CACHE_DIR="$tmpd/cache" "$compiler" emit-ir "$fixture" --stdlib "$root/stdlib" \
	--freestanding -T none/arm64 --runtime basic --linker-script "$linker_script" \
	-o "$tmpd/basic.ll" --force >/dev/null || fail "could not emit basic runtime IR"
if grep -q 'runtimeRawAlloc\|__meh_heap_' "$tmpd/basic.ll"; then
	fail "basic aggregate IR depends on the heap"
fi

MEH_CACHE_DIR="$tmpd/build-cache" "$compiler" build "$fixture" --stdlib "$root/stdlib" \
	--freestanding -T none/arm64 --runtime basic --linker-script "$linker_script" \
	-o "$tmpd/basic" --force >/dev/null || fail "could not link basic runtime fixture"
[ -z "$("$llvm_nm" --undefined-only "$tmpd/basic.elf")" ] || fail "basic runtime ELF has undefined symbols"
if "$llvm_nm" "$tmpd/basic.elf" | grep -Eq 'runtimeRaw(Alloc|Free)|__meh_heap_'; then
	fail "basic runtime ELF refers to heap storage"
fi

if [ -n "${ARM64_BASIC_QEMU:-}" ]; then
	mkdir "$tmpd/boot"
	cp "$fixture" "$tmpd/boot/main.meh"
	sed 's/0x200000/0x40080000/' "$linker_script" >"$tmpd/boot/kernel.ld"
	cat >"$tmpd/boot/start.S" <<'ASM'
.section .text._start,"ax",%progbits
.global _start
_start:
	mov x0, #0x41000000
	mov sp, x0
	bl mehfn.KernelMain
	cmp x0, #42
	cset x2, ne
	adr x1, result
	str x2, [x1, #8]
	mov x0, #0x20
	hlt #0xf000
	b .
.p2align 3
result:
	.quad 0x20026
	.quad 1
ASM
	MEH_CACHE_DIR="$tmpd/build-cache" "$compiler" build "$tmpd/boot/main.meh" --stdlib "$root/stdlib" \
		--freestanding -T none/arm64 --runtime basic --linker-script "$tmpd/boot/kernel.ld" \
		--format elf,raw -o "$tmpd/basic-boot" --force >/dev/null || fail "could not build the QEMU fixture"
	limit=$(command -v gtimeout || command -v timeout)
	for format in elf img; do
		"$limit" -k 2 15 "$ARM64_BASIC_QEMU" -M virt -cpu cortex-a72 -nographic -monitor none \
			-serial none -nic none -semihosting-config enable=on,target=native -kernel "$tmpd/basic-boot.$format" ||
			fail "$format did not return 42 in QEMU"
	done
fi

echo "basic runtime: ok"

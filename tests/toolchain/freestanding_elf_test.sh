#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${MEH_COMPILER:-${1:-"$root/mehc/mehc"}}
tmpd=$(mktemp -d "${TMPDIR:-/tmp/meh-build}/meh-freestanding-elf.XXXXXX")
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmpd"; else printf 'Freestanding ELF artefacts: %s\n' "$tmpd" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
export MEH_EXTERNAL_TOOLS=deny MEH_CACHE_DIR="$tmpd/cache"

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
llvm_objdump=$(find_tool llvm-objdump)
lld=$(find_tool ld.lld)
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
"$llvm_objdump" -d "$minimal.elf" >"$tmpd/facilities.dis"
grep -Eiq 'dc[[:space:]]+cvac' "$tmpd/facilities.dis" || fail "cache clean lowering missing"
grep -Eiq 'mrs[[:space:]].*ctr_el0' "$tmpd/facilities.dis" || fail "cache-line discovery lowering missing"
grep -Eiq 'msr[[:space:]]+tpidr_el1' "$tmpd/facilities.dis" || fail "system register write missing"
"$llvm_nm" "$minimal.elf" | grep -Eq '^[[:xdigit:]]*0 [Tt] mehfn\.KernelMain$' || fail "function alignment missing"

"$compiler" build "$fixture/kernel.meh" --stdlib "$root/stdlib" --freestanding \
	-T none/arm64 --linker-script "$fixture/kernel.ld" --format raw \
	-o "$tmpd/raw-only" --force >/dev/null 2>&1 || fail "raw-only build failed"
[ -s "$tmpd/raw-only.img" ] || fail "raw-only output missing"
[ ! -e "$tmpd/raw-only.elf" ] || fail "raw-only build emitted an ELF file"

expect_failure()
{
	pattern=$1
	shift
	if "$compiler" build "${failure_source:-$fixture/kernel.meh}" --stdlib "$root/stdlib" "$@" \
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

mkdir "$tmpd/regions"
cat > "$tmpd/regions/main.meh" <<'MEH'
@asm aarch64-none-elf "start.S"

fn KernelMain() { for {} }
MEH
cat > "$tmpd/regions/start.S" <<'ASM'
.text
.p2align 2
.globl _start
_start: b _start
.data
.p2align 3
.quad 0x123456789abcdef0
.section .rodata,"a"
.word 0x10203040
ASM
cat > "$tmpd/regions/layout.ld" <<'LD'
ENTRY(_start)
MEMORY { INCLUDE memory.ld }
PHDRS { code PT_LOAD FLAGS(5); data PT_LOAD FLAGS(6); constants PT_LOAD FLAGS(4); }
SECTIONS {
	.text : { *(.text) } :code
	INCLUDE "sections.ld"
	load_data = LOADADDR(.data);
	ASSERT(ADDR(.text) == ORIGIN(ROM), "text origin")
	ASSERT(LENGTH(RAM) == 4096 && SIZEOF(.data) == 8, "RAM extent")
}
LD
cat > "$tmpd/regions/memory.ld" <<'LD'
ROM (rx) : ORIGIN = 0x200000, LENGTH = 1K
RAM (w) : ORIGIN = 0x400000, LENGTH = 4K
RODATA (r) : ORIGIN = 0x300000, LENGTH = 4K
LD
cat > "$tmpd/regions/sections.ld" <<'LD'
.data : { KEEP(*(.data)) } >RAM AT>ROM :data
.rodata 0x300000 : AT(ORIGIN(ROM) + 0x40) { KEEP(*(.rodata)) } >RODATA :constants
LD

"$compiler" build "$tmpd/regions/main.meh" --stdlib "$root/stdlib" --freestanding \
	-T none/arm64 --linker-script "$tmpd/regions/layout.ld" --format elf,raw \
	-o "$tmpd/regions/native" --force > "$tmpd/regions.log" 2>&1 || {
	cat "$tmpd/regions.log" >&2; fail "memory-region build failed"
}
${CC:-clang} --target=aarch64-none-elf -c "$tmpd/regions/start.S" -o "$tmpd/regions/start.o"
(
	cd "$tmpd/regions"
	"$lld" --gc-sections -T layout.ld start.o -o reference.elf
)
for mode in native reference; do
	"$llvm_readelf" -lW "$tmpd/regions/$mode.elf" | awk '$1 == "LOAD" { print $3, $4, $5, $6 }' | sort > "$tmpd/$mode.loads"
	"$llvm_nm" "$tmpd/regions/$mode.elf" | awk '$NF == "load_data" { print $1 }' > "$tmpd/$mode.load-symbol"
done
cmp "$tmpd/reference.loads" "$tmpd/native.loads" || fail "run or load segments differ from LLD"
cmp "$tmpd/reference.load-symbol" "$tmpd/native.load-symbol" || fail "LOADADDR differs from LLD"
"$llvm_objcopy" -O binary "$tmpd/regions/reference.elf" "$tmpd/regions/reference.img"
cmp "$tmpd/regions/reference.img" "$tmpd/regions/native.img" || fail "load image differs from LLD"

cat > "$tmpd/regions/headers.ld" <<'LD'
ENTRY(_start)
PHDRS {
	headers PT_PHDR PHDRS;
	code PT_LOAD FILEHDR PHDRS;
	stack PT_GNU_STACK FLAGS(6);
}
SECTIONS {
	. = 0x200000 + SIZEOF_HEADERS;
	.text : { *(.text) }
}
LD
"$compiler" build "$tmpd/regions/main.meh" --stdlib "$root/stdlib" --freestanding \
	-T none/arm64 --linker-script "$tmpd/regions/headers.ld" -o "$tmpd/regions/native-headers" \
	--force > "$tmpd/headers.log" 2>&1 || {
	cat "$tmpd/headers.log" >&2; fail "ELF header mapping failed"
}
"$lld" --gc-sections -T "$tmpd/regions/headers.ld" "$tmpd/regions/start.o" -o "$tmpd/regions/reference-headers.elf"
for mode in native reference; do
	"$llvm_readelf" -lW "$tmpd/regions/$mode-headers.elf" | awk '$1 ~ /^(PHDR|LOAD|GNU_STACK)$/ { print }' > "$tmpd/$mode.headers"
done
cmp "$tmpd/reference.headers" "$tmpd/native.headers" || fail "mapped ELF headers differ from LLD"

sed 's/LENGTH = 4K/LENGTH = 4/' "$tmpd/regions/memory.ld" > "$tmpd/regions/overflow.ld"
sed 's/memory.ld/overflow.ld/' "$tmpd/regions/layout.ld" > "$tmpd/regions/check-overflow.ld"
failure_source="$tmpd/regions/main.meh"
expect_failure "overflows memory region 'RAM'" --freestanding -T none/arm64 --linker-script "$tmpd/regions/check-overflow.ld"
sed 's/LENGTH = 1K/LENGTH = 8/' "$tmpd/regions/memory.ld" > "$tmpd/regions/overflow.ld"
expect_failure "overflows memory region 'ROM'" --freestanding -T none/arm64 --linker-script "$tmpd/regions/check-overflow.ld"
printf 'INCLUDE cycle.ld\n' > "$tmpd/regions/cycle.ld"
expect_failure 'INCLUDE cycle' --freestanding -T none/arm64 --linker-script "$tmpd/regions/cycle.ld"

echo "freestanding_elf_test: ok"

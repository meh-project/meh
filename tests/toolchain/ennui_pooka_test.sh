#!/usr/bin/env bash
set -euo pipefail
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${MEH_COMPILER:-${1:-"$root/mehc/mehc"}}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-ennui-pooka.XXXXXX")
cleanup() {
	status=$?
	if (( status == 0 )); then rm -rf "$tmp"; else printf 'Ennui POOKA test artefacts: %s\n' "$tmp" >&2; fi
}
trap cleanup EXIT
timeout_bin=$(command -v gtimeout || command -v timeout)
find_tool() {
	command -v "$1" || {
		for prefix in /opt/homebrew/opt/llvm /usr/local/opt/llvm /usr/lib/llvm-23; do
			if [[ -x $prefix/bin/$1 ]]; then printf '%s\n' "$prefix/bin/$1"; return; fi
		done
		return 1
	}
}
run_build() {
	local log=$1; shift
ruby "$root/tests/toolchain/localise_compiler_fixture.rb" "$tmp/unit"
	if ! "$timeout_bin" -k 5 180 "$compiler" build "$@" --stdlib "$root/stdlib" > "$log" 2>&1; then
		cat "$log" >&2; return 1
	fi
}
expect_failure() {
	local label=$1 message=$2; shift 2
	if "$timeout_bin" -k 5 60 "$compiler" build "$@" --stdlib "$root/stdlib" > "$tmp/$label.log" 2>&1; then
		printf 'Unexpected success: %s\n' "$label" >&2; exit 1
	fi
	grep -F -- "$message" "$tmp/$label.log"
}
export MEH_CACHE_DIR=$tmp/cache
mkdir "$tmp/unit"
cp "$root/mehc/pooka_elf.meh" "$tmp/unit/pooka_elf.meh"
cp "$root/tests/toolchain/fixtures/ennui_pooka/elf_unit.meh" "$tmp/unit/main.meh"
"$(find_tool llvm-mc)" --triple=aarch64-none-elf --mcpu=cortex-a76 --filetype=obj \
	"$root/tests/toolchain/fixtures/ennui_pooka/relocations.s" -o "$tmp/reference.o"
run_build "$tmp/adapter.log" "$tmp/unit" --runtime full --static-runtime --static-stdlib --opt=balanced -o "$tmp/adapter"
MEH_LEAK=1 "$timeout_bin" -k 5 60 "$tmp/adapter" "$tmp/reference.o" > "$tmp/adapter.stdout" 2> "$tmp/adapter.stderr"
grep -Fx 'POOKA ELF adapter checks passed' "$tmp/adapter.stdout"
printf 'meh leak report: 0 object(s) never freed (0 bytes total)
' > "$tmp/expected-leaks"
cmp "$tmp/expected-leaks" "$tmp/adapter.stderr"
run_build "$tmp/mld.log" "$root/tools/mld/main.meh" --static-runtime --static-stdlib --opt=balanced -o "$tmp/mld"
for value in 42 1234605616436508552; do
	printf 'fn Entry() int64 { ret %s }\n' "$value" > "$tmp/entry.meh"
	options=("$tmp/entry.meh" --target ennui/arm64 --cpu cortex-a76 --runtime none --opt=balanced)
	run_build "$tmp/object-$value.log" "${options[@]}" --format pooka --verbose -o "$tmp/object-$value"
	identity=$(shasum -a 256 "$tmp/object-$value.pook" | awk '{print $1}')
	"$tmp/mld" --format encl3 --entry mehfn.Entry --abi 2 --build-id "$identity" -o "$tmp/linked-$value.encl" "$tmp/object-$value.pook"
	if [[ $value == 42 ]]; then
		run_build "$tmp/direct-$value.log" "${options[@]}" -o "$tmp/direct-$value"
	else
		run_build "$tmp/direct-$value.log" "${options[@]}" --format encl3 -o "$tmp/direct-$value"
	fi
	cmp "$tmp/linked-$value.encl" "$tmp/direct-$value.encl"
	ruby "$root/tests/toolchain/fixtures/ennui_pooka/verify_encl.rb" "$tmp/direct-$value.encl" "$value" encl3 "$tmp/object-$value.pook"
	run_build "$tmp/legacy-$value.log" "${options[@]}" --format encl -o "$tmp/legacy-$value"
	"$tmp/mld" --entry mehfn.Entry --abi 2 -o "$tmp/legacy-linked-$value.encl" "$tmp/object-$value.pook"
	cmp "$tmp/legacy-$value.encl" "$tmp/legacy-linked-$value.encl"
	ruby "$root/tests/toolchain/fixtures/ennui_pooka/verify_encl.rb" "$tmp/legacy-$value.encl" "$value" encl
	if grep -E '/(opt|llc|llvm-mc|cc|ld|ld.lld)( |$)' "$tmp/object-$value.log"; then
		echo 'POOKA output invoked an assembler or system linker' >&2; exit 1
	fi
done
mkdir "$tmp/constant"
cp "$root/tests/toolchain/fixtures/ennui_pooka/constant."* "$tmp/constant/"
for format in pooka encl3; do
	run_build "$tmp/constant-$format.log" "$tmp/constant/constant.meh" --target ennui/arm64 --cpu cortex-a76 --runtime none --format "$format" --opt=balanced -o "$tmp/constant-$format"
done
ruby "$root/tests/toolchain/fixtures/ennui_pooka/verify_encl.rb" "$tmp/constant-encl3.encl" embedded encl3 "$tmp/constant-pooka.pook"
# Mutable definitions must use direct image-relative DATA/BSS accesses, not
# GOT relocations or loader patches to executable instructions.
for format in pooka encl3; do
	run_build "$tmp/mutable-$format.log" "$root/tests/toolchain/fixtures/ennui_pooka/mutable.meh" --target ennui/arm64 --cpu cortex-a76 --runtime none --entry mehfn.Entry --format "$format" --opt=balanced -o "$tmp/mutable-$format"
done
ruby "$root/tests/toolchain/fixtures/ennui_pooka/verify_encl.rb" "$tmp/mutable-encl3.encl" mutable encl3 "$tmp/mutable-pooka.pook"
# The generic CPU default remains functional, independently of Cortex-A76.
run_build "$tmp/generic.log" "$tmp/entry.meh" --target ennui/arm64 --opt=balanced -o "$tmp/generic"
ruby "$root/tests/toolchain/fixtures/ennui_pooka/verify_encl.rb" "$tmp/generic.encl" "$value" encl3
mkdir "$tmp/native-assembly"
cat > "$tmp/native-assembly/programme.meh" <<'MEH'
@asm none/arm64 "boot.s"
fn Entry() int64 { ret 42 }
MEH
cat > "$tmp/native-assembly/boot.s" <<'ASM'
.file "boot.s"
.equ MODE, 1
.if MODE == 1
.equ SIZE, (1 << 4)
.else
.equ SIZE, 0
.endif
.section .text.boot,"ax"
.p2align 2
.prefalign 4, .Lend, nop
.global Boot
.type Boot,%function
Boot:
.LtableBase:
	mrs x9, CurrentEL
	.p2align 5,,16
	.p2align 2,0x0
	msr ttbr0_el1, x9
.LtableTarget:
	mrs x9, fpcr
	madd x4, x1, x4, x0
	tst x4, #4
	umaddl x4, w1, w2, x0
	lsr w8, w9, w8
	ldur x2, [x0, #8]
	dup v0.8b, w1
	str d0, [x10], #8
	add x3, x3, w2, uxtb
	ubfx w2, w3, #8, #4
	ubfiz w2, w3, #8, #4
	bics w2, w2, w3, lsl #2
	cinc w3, w2, eq
	csetm x4, ne
	rev w4, w2
	umulh x1, x2, x3
	ccmp x0, #31, #15, ne
	ccmn x0, xzr, #0, hi
	cneg w0, w8, hs
	smaddl x4, w1, w2, x0
	asr x2, x3, #8
	sbfx x3, x4, #3, #5
	cinv w8, w8, ne
	ldrsb x3, [x4, #1]
	ldursh w3, [x4, #-1]
	movi v1.2d, #0x0000ff0000ff0000
	movi v0.2s, #4, lsl #16
	ld1 { v0.s }[2], [x12]
	mov v0.s[1], v0.s[2]
	mov v0.s[0], w8
	mov s1, v0.s[1]
	cmeq v0.4s, v1.4s, #0
	cmtst v0.4s, v1.4s, v1.4s
	xtn v0.4h, v0.4s
	addv h1, v0.4h
	addp d1, v1.2d
	uaddw2 v1.4s, v1.4s, v0.8h
	ext v0.16b, v0.16b, v1.16b, #8
	tbl v2.16b, {v0.16b, v1.16b}, v2.16b
	adrp x11, .Lmessage
	add x11, x11, :lo12:.Lmessage
	b.ne Helper
	ldr x0, =SIZE
	ret
.Lend:
.size Boot, .Lend-Boot
.ltorg
.global Helper
Helper:
.rept 2
	mov x10, x10
.endr
	ret
.section .rodata.boot,"a",@progbits
.byte (.LtableTarget-.LtableBase)>>2
.hword (.LtableTarget-.LtableBase)
.space 2,0x5a
.section .rodata.str1.1,"aMS",@progbits,1
.Lmessage:
.asciz "quoted \"//\", escaped\tcomma, and octal \101"
.section .rodata.cst8,"aM",@progbits,8
.quad 42
.section .bss
.balign 16
state: .space 8 * SIZE
.ident "assembly fixture"
.section ".note.GNU-stack","",@progbits
.addrsig
.addrsig_sym Boot
ASM
native_options=("$tmp/native-assembly/programme.meh" --target ennui/arm64 --cpu cortex-a76 --runtime none --format pooka --opt=balanced)
MEH_EXTERNAL_TOOLS=deny run_build "$tmp/native-assembly.log" "${native_options[@]}" -o "$tmp/native-boot"
"$tmp/mld" --format encl3 --entry mehfn.Entry --abi 2 --build-id test-native-assembly -o "$tmp/native-boot.encl" "$tmp/native-boot.pook"
cat > "$tmp/kernel.ld" <<'SCRIPT'
ENTRY(Boot)
PHDRS {
 text PT_LOAD FLAGS(5);
 rodata PT_LOAD FLAGS(4);
 data PT_LOAD FLAGS(6);
}
SECTIONS {
 . = 0x80000;
 ASSERT(. == 0x80000, "initial location")
 .text : { KEEP(*(.text.boot)) *(.text*) } :text
 . = ALIGN(0x1000);
 .rodata : { KEEP(*(.rodata*)) } :rodata
 . = ALIGN(0x1000);
 .bss (NOLOAD) : {
  bss_start = .;
  KEEP(*(.bss))
  reserved = .;
  . += 5 * 3 * 8;
  bss_end = .;
 } :data
 ASSERT((bss_start & 0xfff) == 0 && (bss_end - reserved) == 120, "kernel extent")
}
SCRIPT
kernel_options=("${native_options[@]}" --linker-script "$tmp/kernel.ld")
MEH_EXTERNAL_TOOLS=deny run_build "$tmp/kernel.log" "${kernel_options[@]}" -o "$tmp/kernel"
"$tmp/mld" --format elf,raw -o "$tmp/kernel" "$tmp/kernel.pook"
"$(find_tool llvm-readelf)" -lW "$tmp/kernel.elf" > "$tmp/kernel.headers"
grep -Fx 'Entry point 0x80000' "$tmp/kernel.headers"
awk '/^  LOAD / { print $(NF-2) $(NF-1) }' "$tmp/kernel.headers" | grep -Fx RE
grep -Eq '^  LOAD .* R +0x1000$' "$tmp/kernel.headers"
grep -Eq '^  LOAD .* RW +0x1000$' "$tmp/kernel.headers"
"$(find_tool llvm-readelf)" --symbols "$tmp/kernel.elf" > "$tmp/kernel.symbols"
grep -Eq ' FUNC +GLOBAL +DEFAULT +[0-9]+ Boot$' "$tmp/kernel.symbols"
"$(find_tool llvm-objcopy)" -O binary "$tmp/kernel.elf" "$tmp/reference.img"
cmp "$tmp/kernel.img" "$tmp/reference.img"
"$tmp/mld" --format elf --entry Helper -o "$tmp/override.elf" "$tmp/kernel.pook"
if cmp -s "$tmp/kernel.elf" "$tmp/override.elf"; then
	echo 'Explicit entry did not change the kernel ELF' >&2; exit 1
fi
expect_link_failure() {
	local message=$1; shift
	if "$tmp/mld" "$@" > "$tmp/mld-rejected.log" 2>&1; then
		echo 'Unexpected kernel link success' >&2; exit 1
	fi
	grep -F -- "$message" "$tmp/mld-rejected.log"
}
expect_link_failure 'requires an embedded SCRP linker script' --format elf -o "$tmp/rejected.elf" "$tmp/native-boot.pook"
expect_link_failure 'multiple SCRP linker scripts' --format elf -o "$tmp/rejected.elf" "$tmp/kernel.pook" "$tmp/kernel.pook"
expect_link_failure 'SCRP' --entry Boot -o "$tmp/rejected.encl" "$tmp/kernel.pook"
ruby - "$tmp/kernel.pook" "$tmp/kernel.ld" "$tmp/bad-symbol-layout.pook" <<'RUBY'
data = File.binread(ARGV.fetch(0))
def chunk(data, tag, offset, finish)
	while offset + 8 <= finish
		length = data.byteslice(offset + 4, 4).unpack1('V')
		payload = offset + 8
		raise 'invalid POOKA chunk extent' if payload + length > finish
		return [payload, length] if data.byteslice(offset, 4) == tag
		offset = payload + length + (length & 1)
	end
	raise "missing #{tag}"
end
meta, extent = chunk(data, 'META', 12, data.bytesize)
script, length = chunk(data, 'SCRP', meta, meta + extent)
raise 'SCRP changed the script bytes' unless data.byteslice(script, length) == File.binread(ARGV.fetch(1))
symbols, = chunk(data, 'ELSY', meta, meta + extent)
data.setbyte(symbols, 255)
File.binwrite(ARGV.fetch(2), data)
RUBY
expect_link_failure 'invalid ELSY metadata' --format elf -o "$tmp/rejected.elf" "$tmp/bad-symbol-layout.pook"
printf 'preserve\n' > "$tmp/conflict.img"
expect_link_failure 'output already exists' --format elf,raw -o "$tmp/conflict" "$tmp/kernel.pook"
grep -Fx preserve "$tmp/conflict.img"
[[ ! -e $tmp/conflict.elf ]]
sed 's/== 120/== 121/' "$tmp/kernel.ld" > "$tmp/edited.ld"
mv "$tmp/edited.ld" "$tmp/kernel.ld"
MEH_EXTERNAL_TOOLS=deny run_build "$tmp/edited-script.log" "${kernel_options[@]}" -o "$tmp/rejected"
if cmp -s "$tmp/kernel.pook" "$tmp/rejected.pook"; then
	echo 'Script-only edit did not change the POOKA object' >&2; exit 1
fi
expect_link_failure 'ASSERT failed: kernel extent' --format elf,raw -o "$tmp/rejected" "$tmp/rejected.pook"
[[ ! -e $tmp/rejected.elf && ! -e $tmp/rejected.img ]]
rm "$tmp/rejected.pook"
printf '\n.text\n\tmrs x0, not_a_system_register\n' >> "$tmp/native-assembly/boot.s"
expect_failure unsupported-assembly "unsupported system register 'not_a_system_register'" "${native_options[@]}" -o "$tmp/native-rejected"
grep -Eq "error: .*boot[.]s:[0-9]+: unsupported system register" "$tmp/unsupported-assembly.log"
[[ ! -e "$tmp/native-rejected.pook" ]]
cp "$tmp/direct-42.encl" "$tmp/keep-encl.encl"
expect_failure existing-encl 'exists' "${options[@]}" -o "$tmp/keep-encl"
cmp "$tmp/direct-42.encl" "$tmp/keep-encl.encl"
# A rejected build must preserve an existing object, including without --force.
cp "$tmp/object-42.pook" "$tmp/keep.pook"
expect_failure existing 'exists' "${options[@]}" --format pooka -o "$tmp/keep"
cmp "$tmp/object-42.pook" "$tmp/keep.pook"
expect_failure hosted "requires target 'ennui/arm64'" "$tmp/entry.meh" --format pooka -o "$tmp/rejected"
expect_failure hosted-encl3 "requires target 'ennui/arm64'" "$tmp/entry.meh" --format encl3 -o "$tmp/rejected"
expect_failure runtime 'POOKA requires --runtime none' "${options[@]}" --runtime full --format pooka -o "$tmp/rejected"
expect_failure debug 'debug information is not yet supported' "${options[@]}" --format pooka --debug-info -o "$tmp/rejected"
[[ ! -e $tmp/rejected.pook && ! -e $tmp/rejected.encl ]] || exit 1
printf 'Ennui POOKA compilation and ENCL linking pass\n'

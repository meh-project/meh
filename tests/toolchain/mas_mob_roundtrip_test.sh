#!/bin/sh
# Closed-loop mas -> mob -> mas round-trip verification across amd64, arm64, and cortex-a76.
set -eu

mas=${1:?usage: mas_mob_roundtrip_test.sh /path/to/mas /path/to/mob}
mob=${2:?usage: mas_mob_roundtrip_test.sh /path/to/mas /path/to/mob}

dir=$(mktemp -d "${TMPDIR:-/tmp}/mas-mob-rt.XXXXXX")
trap 'rm -rf "$dir"' EXIT

roundtrip_case() {
	name=$1
	target=$2
	cpu=$3
	src=$4
	code_section=$5

	obj1="$dir/${name}.1.o"
	asm2="$dir/${name}.rt.s"
	obj2="$dir/${name}.2.o"
	hex1="$dir/${name}.1.hex"
	hex2="$dir/${name}.2.hex"
	rel1="$dir/${name}.1.rel"
	rel2="$dir/${name}.2.rel"

	"$mas" -T "$target" --cpu "$cpu" -o "$obj1" "$src"
	"$mob" --cpu "$cpu" --emit-asm "$obj1" > "$asm2"
	"$mas" -T "$target" --cpu "$cpu" -o "$obj2" "$asm2"

	"$mob" --hex --section "$code_section" "$obj1" > "$hex1"
	"$mob" --hex --section "$code_section" "$obj2" > "$hex2"
	diff -u "$hex1" "$hex2"

	"$mob" --relocs --section "$code_section" "$obj1" > "$rel1"
	"$mob" --relocs --section "$code_section" "$obj2" > "$rel2"
	diff -u "$rel1" "$rel2"

	# Also verify human-readable -d disassembly runs cleanly.
	"$mob" -d --cpu "$cpu" "$obj1" > "$dir/${name}.dis"
	test -s "$dir/${name}.dis"
	echo "PASS: $name ($target --cpu $cpu)"
}

# 1. AMD64 ELF (linux/amd64)
cat > "$dir/amd64_elf.s" <<'EOF'
.text
.globl starter_amd64
starter_amd64:
	pushq %rbp
	movq %rsp, %rbp
	movq %rdi, %rax
	addq %rsi, %rax
	subq $1, %rax
	cmpq $0, %rax
	je .Ldone
	callq ext_helper
.Ldone:
	popq %rbp
	retq
.data
.globl starter_data
starter_data:
	.byte 0x11, 0x22, 0x33, 0x44
	.quad ext_helper
EOF
roundtrip_case "amd64_elf" "linux/amd64" "x86-64" "$dir/amd64_elf.s" ".text"

# 2. AMD64 Mach-O (darwin/amd64)
cat > "$dir/amd64_macho.s" <<'EOF'
.section __TEXT,__text,regular,pure_instructions
.globl _starter_amd64
_starter_amd64:
	pushq %rbp
	movq %rsp, %rbp
	movq %rdi, %rax
	xorq %rsi, %rax
	cmpq $0, %rax
	jne Lskip
	callq _ext_helper
Lskip:
	popq %rbp
	retq
EOF
roundtrip_case "amd64_macho" "darwin/amd64" "x86-64" "$dir/amd64_macho.s" "__TEXT,__text"

# 3. AMD64 COFF (windows/amd64)
cat > "$dir/amd64_coff.s" <<'EOF'
.text
.globl starter_win
starter_win:
	pushq %rbp
	movq %rsp, %rbp
	movq %rcx, %rax
	addq %rdx, %rax
	callq ext_win_helper
	popq %rbp
	retq
EOF
roundtrip_case "amd64_coff" "windows/amd64" "x86-64" "$dir/amd64_coff.s" ".text"

# 4. ARM64 baseline ELF (linux/arm64 --cpu generic)
cat > "$dir/arm64_generic.s" <<'EOF'
.text
.globl starter_arm64
starter_arm64:
	stp x29, x30, [sp, #-16]!
	mov x29, sp
	add x0, x0, x1
	cbz x0, .Lret
	bl ext_arm_helper
.Lret:
	ldp x29, x30, [sp], #16
	ret
.data
.globl arm_data
arm_data:
	.byte 0xde, 0xad, 0xbe, 0xef
EOF
roundtrip_case "arm64_generic_elf" "linux/arm64" "generic" "$dir/arm64_generic.s" ".text"

# 5. ARM64 Mach-O (darwin/arm64 --cpu apple-m1)
cat > "$dir/arm64_macho.s" <<'EOF'
.section __TEXT,__text,regular,pure_instructions
.globl _starter_arm64
_starter_arm64:
	stp x29, x30, [sp, #-16]!
	mov x29, sp
	adrp x8, _ext_sym@PAGE
	add x8, x8, _ext_sym@PAGEOFF
	add x0, x0, x8
	bl _ext_fn
	ldp x29, x30, [sp], #16
	ret
EOF
roundtrip_case "arm64_apple_macho" "darwin/arm64" "apple-m1" "$dir/arm64_macho.s" "__TEXT,__text"

# 6. Cortex-A76 ELF (linux/arm64 --cpu cortex-a76: DotProd, RCPC, FP16, LSE, CRC, OS/kernel sysops)
cat > "$dir/arm64_a76.s" <<'EOF'
.text
.globl a76_kernel_slice
a76_kernel_slice:
	mrs x1, sctlr_el1
	mrs x2, ttbr1_el1
	mrs x3, icc_iar1_el1
	msr tpidr_el1, x0
	msr icc_eoir1_el1, x3
	dc civac, x0
	dc zva, x0
	ic iallu
	tlbi vmalle1is
	tlbi vae1is, x0
	dmb ish
	dmb ishld
	dsb ishst
	dsb nsh
	isb
	ldaddal x1, x2, [x0]
	crc32x w0, w0, x2
	sdot v0.2s, v1.8b, v2.8b
	sdot v3.4s, v4.16b, v5.16b
	udot v6.2s, v7.8b, v8.8b
	udot v9.4s, v10.16b, v11.16b
	ldapr w1, [x0]
	ldapr x2, [x0]
	ldaprb w3, [x0]
	ldaprh w4, [x0]
	fadd h0, h1, h2
	fsub h3, h4, h5
	fmul h6, h7, h8
	fdiv h9, h10, h11
	bl ext_a76_helper
	ret
EOF
roundtrip_case "arm64_cortex_a76_elf" "linux/arm64" "cortex-a76" "$dir/arm64_a76.s" ".text"

# 7. AMD64 x86-64-v2 ELF (POPCNT + atomics + scalar FP)
cat > "$dir/amd64_v2.s" <<'EOF'
.text
.globl amd64_v2_slice
amd64_v2_slice:
	popcntl %esi, %eax
	popcntq %rdi, %rax
	addsd %xmm1, %xmm0
	lock xaddq %rax, (%rdi)
	retq
EOF
roundtrip_case "amd64_v2_elf" "linux/amd64" "x86-64-v2" "$dir/amd64_v2.s" ".text"

# 8. Negative CPU profile guardrail tests
for pair in \
	"generic:ldaddal x1, x2, [x0]" \
	"generic:sdot v0.4s, v1.16b, v2.16b" \
	"generic:udot v0.2s, v1.8b, v2.8b" \
	"generic:ldapr x0, [x1]" \
	"generic:fadd h0, h1, h2" \
	"apple-m1:sdot v0.4s, v1.16b, v2.16b" \
	"apple-m1:ldapr x0, [x1]" \
	"cortex-a76:bti c" \
	"cortex-a76:paciasp"
do
	cpu=${pair%%:*}
	insn=${pair#*:}
	printf '.text\nneg_fn:\n\t%s\n\tret\n' "$insn" > "$dir/neg_insn.s"
	if "$mas" -T linux/arm64 --cpu "$cpu" -o "$dir/neg_insn.o" "$dir/neg_insn.s" 2>/dev/null; then
		echo "FAIL: arm64 --cpu $cpu accepted '$insn'" >&2
		exit 1
	fi
	echo "PASS: negative arm64 --cpu $cpu rejects '$insn'"
done

cat > "$dir/neg_popcnt.s" <<'EOF'
.text
neg_popcnt:
	popcntq %rdi, %rax
	retq
EOF
if "$mas" -T linux/amd64 --cpu x86-64 -o "$dir/neg_popcnt.o" "$dir/neg_popcnt.s" 2>/dev/null; then
	echo "FAIL: amd64 --cpu x86-64 accepted popcntq" >&2
	exit 1
fi
echo "PASS: negative amd64 --cpu x86-64 rejects popcntq"

cat > "$dir/neg_arch_escalate.s" <<'EOF'
.arch armv8-a+lse
.text
neg_arch:
	ldaddal x1, x2, [x0]
	ret
EOF
if "$mas" -T linux/arm64 --cpu generic -o "$dir/neg_arch.o" "$dir/neg_arch_escalate.s" 2>/dev/null; then
	echo "FAIL: generic arm64 allowed .arch escalation to +lse" >&2
	exit 1
fi
echo "PASS: negative generic arm64 rejects .arch escalation"

cat > "$dir/neg_post_v82.s" <<'EOF'
.arch armv8-a+sve
.text
neg_sve:
	ret
EOF
if "$mas" -T linux/arm64 --cpu cortex-a76 -o "$dir/neg_sve.o" "$dir/neg_post_v82.s" 2>/dev/null; then
	echo "FAIL: cortex-a76 accepted unsupported +sve extension" >&2
	exit 1
fi
echo "PASS: negative cortex-a76 rejects +sve"

# 10. Ennui ARM64 POOKA direct emission + round-trip
cat > "$dir/ennui_pooka.s" <<'EOF'
.text
.globl ennui_entry
ennui_entry:
	adrp x0, ennui_table
	add x0, x0, :lo12:ennui_table
	sdot v0.4s, v1.16b, v2.16b
	ldapr x1, [x0]
	bl ennui_helper
	ret
.data
.p2align 3
.globl ennui_table
ennui_table:
	.quad ennui_entry
	.byte 0xde, 0xad, 0xbe, 0xef
.bss
.p2align 3
.globl ennui_scratch
ennui_scratch:
	.zero 32
EOF
roundtrip_case "ennui_pooka" "ennui/arm64" "cortex-a76" "$dir/ennui_pooka.s" ".text"
# Verify direct POOKA container format (no ELF wrapper) and data relocation parity.
"$mob" "$dir/ennui_pooka.1.o" | grep -q "^POOK version "
"$mob" --hex --section .data "$dir/ennui_pooka.1.o" > "$dir/ennui_pooka.data1.hex"
"$mob" --hex --section .data "$dir/ennui_pooka.2.o" > "$dir/ennui_pooka.data2.hex"
diff -u "$dir/ennui_pooka.data1.hex" "$dir/ennui_pooka.data2.hex"
"$mob" --relocs --section .data "$dir/ennui_pooka.1.o" > "$dir/ennui_pooka.data1.rel"
"$mob" --relocs --section .data "$dir/ennui_pooka.2.o" > "$dir/ennui_pooka.data2.rel"
diff -u "$dir/ennui_pooka.data1.rel" "$dir/ennui_pooka.data2.rel"
echo "PASS: ennui/arm64 POOKA container and data relocation parity"

# 11. AMD64 x86-64-v2 (CRC32 + POPCNT) and x86-64-v3 (TZCNT + LZCNT + CRC32)
cat > "$dir/amd64_v3_elf.s" <<'EOF'
.text
.globl v3_bits
v3_bits:
	popcntq %rdi, %rax
	crc32l %esi, %eax
	crc32q %rdi, %r8
	tzcntl %esi, %eax
	tzcntq %rdi, %r8
	lzcntl %esi, %eax
	lzcntq %r9, %rax
	retq
EOF
roundtrip_case "amd64_v3_elf" "linux/amd64" "x86-64-v3" "$dir/amd64_v3_elf.s" ".text"

for bad_v2 in "tzcntq %rdi, %rax" "lzcntq %rdi, %rax"; do
	cat > "$dir/neg_v2.s" <<EOF
.text
neg_v2:
	$bad_v2
	retq
EOF
	if "$mas" -T linux/amd64 --cpu x86-64-v2 -o "$dir/neg_v2.o" "$dir/neg_v2.s" 2>/dev/null; then
		echo "FAIL: amd64 --cpu x86-64-v2 accepted '$bad_v2'" >&2
		exit 1
	fi
	echo "PASS: negative amd64 --cpu x86-64-v2 rejects '$bad_v2'"
done

cat > "$dir/neg_crc32.s" <<'EOF'
.text
neg_crc32:
	crc32q %rdi, %rax
	retq
EOF
if "$mas" -T linux/amd64 --cpu x86-64 -o "$dir/neg_crc32.o" "$dir/neg_crc32.s" 2>/dev/null; then
	echo "FAIL: amd64 --cpu x86-64 accepted crc32q" >&2
	exit 1
fi
echo "PASS: negative amd64 --cpu x86-64 rejects crc32q"

# 12. Regression coverage: AMD64 memory-source scalar SSE2, ARM64 relocated
# conditional branch, weak symbol preservation, and multi-symbol .bss.
cat > "$dir/amd64_sse_mem.s" <<'EOF'
.text
.globl sse_mem
sse_mem:
	addsd (%rdi), %xmm0
	subsd (%rsi), %xmm0
	mulsd 8(%rdi), %xmm0
	divsd 16(%rsi), %xmm0
	retq
EOF
roundtrip_case "amd64_sse_mem" "linux/amd64" "x86-64" "$dir/amd64_sse_mem.s" ".text"

cat > "$dir/arm64_audit_reg.s" <<'EOF'
.text
.weak weak_entry
weak_entry:
	cbz x0, ext_zero
	b.eq ext_eq
	ret
.bss
.p2align 3
.globl bss_first
bss_first:
	.zero 16
.globl bss_second
bss_second:
	.zero 24
EOF
roundtrip_case "arm64_audit_reg" "linux/arm64" "generic" "$dir/arm64_audit_reg.s" ".text"
grep -q "^\.weak weak_entry$" "$dir/arm64_audit_reg.rt.s"
grep -q "^bss_first:$" "$dir/arm64_audit_reg.rt.s"
grep -q "^bss_second:$" "$dir/arm64_audit_reg.rt.s"
echo "PASS: weak symbol and multi-symbol .bss preservation"

if "$mas" -g -T linux/arm64 -o "$dir/neg_dbg.o" "$dir/arm64_audit_reg.s" 2>/dev/null; then
	echo "FAIL: mas -g silently succeeded instead of reporting unsupported" >&2
	exit 1
fi
echo "PASS: negative mas -g rejects unsupported debug flag"

cat >"$dir/macho_amd64_addends.s" <<'EOF'
.section __TEXT,__text,regular,pure_instructions
.globl _load_addend
_load_addend:
	movq _buf+8(%rip), %rax
	movq _ext@GOTPCREL(%rip), %rcx
	addq %rcx, %rax
	retq
.section __DATA,__data,regular
.globl _buf
_buf:
	.quad _ext+16
	.quad 0x1122334455667788
.globl _data_end
_data_end:
EOF
roundtrip_case "macho_amd64_addends" "darwin/amd64" "x86-64" "$dir/macho_amd64_addends.s" "__TEXT,__text"
grep -q "_buf+8(%rip)" "$dir/macho_amd64_addends.rt.s"
grep -q "_ext@GOTPCREL(%rip)" "$dir/macho_amd64_addends.rt.s"
grep -q "\.quad _ext+16" "$dir/macho_amd64_addends.rt.s"
grep -q "^_data_end:$" "$dir/macho_amd64_addends.rt.s"
echo "PASS: Mach-O AMD64 in-place addends, @GOTPCREL, and end-of-data labels"

if "$mob" --emit-asm --syntax intel "$dir/macho_amd64_addends.1.o" >/dev/null 2>&1; then
	echo "FAIL: mob --emit-asm --syntax intel should have been rejected" >&2
	exit 1
fi
echo "PASS: negative mob --emit-asm --syntax intel rejected"

"$mob" -E "$dir/macho_amd64_addends.1.o" >"$dir/macho_amd64_addends.short.s"
cmp "$dir/macho_amd64_addends.rt.s" "$dir/macho_amd64_addends.short.s"
echo "PASS: mob -E short flag matches --emit-asm"

echo "ALL ROUND-TRIP AND PROFILE GUARDRAIL TESTS PASSED"

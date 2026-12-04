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

# 6. Cortex-A76 ELF (linux/arm64 --cpu cortex-a76)
cat > "$dir/arm64_a76.s" <<'EOF'
.text
.globl a76_kernel_slice
a76_kernel_slice:
	mrs x1, sctlr_el1
	msr tpidr_el1, x0
	dsb ish
	isb
	ldaddal x1, x2, [x0]
	crc32x w0, w0, x2
	bl ext_a76_helper
	ret
EOF
roundtrip_case "arm64_cortex_a76_elf" "linux/arm64" "cortex-a76" "$dir/arm64_a76.s" ".text"

# 7. Negative CPU profile guardrail tests
cat > "$dir/neg_lse.s" <<'EOF'
.text
neg_lse:
	ldaddal x1, x2, [x0]
	ret
EOF
if "$mas" -T linux/arm64 --cpu generic -o "$dir/neg_lse.o" "$dir/neg_lse.s" 2>/dev/null; then
	echo "FAIL: generic arm64 accepted LSE instruction" >&2
	exit 1
fi
echo "PASS: negative generic arm64 rejects LSE"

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

echo "ALL ROUND-TRIP AND PROFILE GUARDRAIL TESTS PASSED"

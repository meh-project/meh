# Sourced by assembly_acceptance_test.sh. Each case names the first subsystem
# under test and the semantic comparison to make against the reference object.
local_cases()
{
	if [ "$architecture" = arm64 ]; then
		add_case scalar-control encoding bytes 'add x0, x1, #17
ret'
		add_case division encoding bytes 'sdiv x0, x1, x2'
		add_case conditional-set encoding bytes 'cset x0, ne'
		add_case sign-extending-load encoding bytes 'ldrsw x0, [x1, #4]'
		add_case float-arithmetic encoding bytes 'fadd d0, d1, d2'
		add_case float-conversion encoding bytes 'fcvtzs x0, d1'
		add_case simd encoding bytes 'add v0.4s, v1.4s, v2.4s'
		add_case system encoding bytes 'mrs x0, cntvct_el0'
		if [ "$cpu" = cortex-a76 ]; then
			add_case cortex-a76-features encoding bytes "$(cat "$fixtures/../cortex_a76/features.s")"
		fi
		if [ "$platform" != darwin ]; then
			add_case lse encoding bytes '.arch armv8-a+lse
ldaddal x0, x1, [x2]'
			add_case literal-pool syntax bytes 'ldr x0, =external_symbol
.ltorg'
		fi
	else
		add_case scalar-control encoding bytes 'addl $17, %eax
retq'
		add_case intel-switch syntax bytes '.intel_syntax noprefix
add eax, 17
.att_syntax
addl $17, %eax'
		add_case sse-register encoding bytes 'addsd %xmm1, %xmm0'
		add_case sse-memory encoding bytes 'addsd 8(%rdi), %xmm0'
		add_case sse-immediate encoding bytes 'shufps $3, %xmm1, %xmm0'
		add_case avx-cleanup encoding bytes 'vzeroupper'
		add_case avx-register encoding bytes 'vaddps %ymm2, %ymm1, %ymm0'
		add_case avx-memory encoding bytes 'vaddps 32(%rdi), %ymm1, %ymm0'
		add_case avx2-immediate encoding bytes 'vpermq $3, %ymm1, %ymm0'
		add_case x87 encoding bytes 'fldt (%rdi)
fstpt (%rsi)'
		add_case endbr encoding bytes 'endbr64'
	fi

	add_case preprocessor syntax bytes '#define N 42
.byte N' S
	add_case include syntax bytes '.include "included.inc"'
	add_case macro syntax bytes '.macro emit n
.byte \n
.endm
emit 3'
	add_case conditional syntax bytes '.if 1
.byte 1
.endif'
	add_case repetition syntax bytes '.rept 2
.byte 1
.endr'
	add_case expression syntax bytes '.set value, 2
.byte value * 3 + 1'
	add_case symbol-difference syntax bytes 'left:
.byte 1
right:
.byte right-left'
	add_case quoted-symbol syntax metadata '.globl "quoted.symbol"
"quoted.symbol":
.byte 1'
	add_case byte-list encoding bytes '.byte 1, 2'
	add_case ascii-string encoding bytes '.ascii "abc"'
	add_case terminated-string encoding bytes '.asciz "def"'
	add_case word-width encoding bytes '.word 0x1234'
	if [ "$platform" = darwin ]; then
		add_case common-symbol object metadata '.comm common_symbol,8,3'
	else
		add_case common-symbol object metadata '.comm common_symbol,8,8'
	fi
	add_case debug-line object debug '.file 1 "probe.s"
.loc 1 9 0
.byte 0'
	add_case unwind-state object debug '.cfi_startproc
.cfi_remember_state
.cfi_def_cfa_offset 32
.byte 0
.cfi_restore_state
.byte 0
.cfi_endproc'
	add_case unwind-personality object unwind '.cfi_startproc
.cfi_personality 0x1b, personality
.cfi_lsda 0x1b, .Llsda
.byte 0
.cfi_endproc
.Llsda:
.byte 0'
	if [ "$platform" = darwin ]; then
		if [ "$architecture" = arm64 ]; then
			add_case got-relocation object metadata 'adrp x0, _external@GOTPAGE
ldr x0, [x0, _external@GOTPAGEOFF]'
			add_case tls-relocation object metadata 'adrp x0, _external@TLVPPAGE
ldr x0, [x0, _external@TLVPPAGEOFF]'
		else
			add_case got-relocation object metadata 'movq _external@GOTPCREL(%rip), %rax'
			add_case tls-relocation object metadata 'movq _external@TLVP(%rip), %rax'
		fi
	else
		add_case merge-section object metadata '.section .rodata.str1.1,"aMS",@progbits,1
.asciz "text"'
		add_case section-group object metadata '.section .text.probe,"axG",@progbits,group_symbol,comdat
.byte 1
.section .rodata.probe,"aG",@progbits,group_symbol,comdat
.quad grouped_external'
		if [ "$architecture" = arm64 ]; then
			add_case got-relocation object metadata 'adrp x0, :got:external
ldr x0, [x0, :got_lo12:external]'
			add_case tls-relocation object metadata 'adrp x0, :gottprel:external
ldr x0, [x0, :gottprel_lo12:external]'
		else
			add_case got-relocation object metadata 'movq external@GOTPCREL(%rip), %rax'
			add_case tls-relocation object metadata 'movq external@GOTTPOFF(%rip), %rax'
		fi
	fi

	# Unknown source syntax must diagnose the directive without publishing an object.
	add_case unknown-directive syntax reject '.meh_inventory_invalid'
}

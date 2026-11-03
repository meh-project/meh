// Hardware-only primitives; callers check AES and polynomial-multiply support.
.text
.p2align 4
.globl _meh_aes_subbyte
.private_extern _meh_aes_subbyte
_meh_aes_subbyte:
	movzbl %dil, %eax
	imull $0x01010101, %eax, %eax
	movd %eax, %xmm0
	pshufd $0, %xmm0, %xmm0
	pxor %xmm1, %xmm1
	aesenclast %xmm1, %xmm0
	movd %xmm0, %eax
	andl $255, %eax
	ret
.globl _meh_aes_encrypt
.private_extern _meh_aes_encrypt
_meh_aes_encrypt:
	movdqu (%rdx), %xmm0
	movdqu (%rdi), %xmm1
	pxor %xmm1, %xmm0
	addq $16, %rdi
	decq %rsi
1:
	movdqu (%rdi), %xmm1
	aesenc %xmm1, %xmm0
	addq $16, %rdi
	decq %rsi
	jnz 1b
	movdqu (%rdi), %xmm1
	aesenclast %xmm1, %xmm0
	movdqu %xmm0, (%rcx)
	ret
.globl _meh_aes_product
.private_extern _meh_aes_product
_meh_aes_product:
	movq %rdi, %xmm0
	movq %rsi, %xmm1
	pclmulqdq $0, %xmm1, %xmm0
	movdqu %xmm0, (%rdx)
	ret
.globl _meh_aes_x86_available
.private_extern _meh_aes_x86_available
_meh_aes_x86_available:
	.cfi_startproc
	pushq %rbx
	.cfi_adjust_cfa_offset 8
	.cfi_offset 3, -16
	xorl %eax, %eax
	cpuid
	cmpl $1, %eax
	jb 1f
	movl $1, %eax
	cpuid
	movl %ecx, %eax
	andl $0x02000002, %eax
	cmpl $0x02000002, %eax
	sete %al
	movzbl %al, %eax
	jmp 2f
1:
	xorl %eax, %eax
2:
	popq %rbx
	.cfi_adjust_cfa_offset -8
	ret
	.cfi_endproc
.subsections_via_symbols

# Hardware primitives selected only after the AES and PCLMULQDQ check.
.text
.p2align 4
.globl meh_aes_subbyte
meh_aes_subbyte:
	movzbl %cl, %eax
	imull $0x01010101, %eax, %eax
	movd %eax, %xmm0
	pshufd $0, %xmm0, %xmm0
	pxor %xmm1, %xmm1
	aesenclast %xmm1, %xmm0
	movd %xmm0, %eax
	andl $255, %eax
	retq

.globl meh_aes_encrypt
meh_aes_encrypt:
	movdqu (%r8), %xmm0
	movdqu (%rcx), %xmm1
	pxor %xmm1, %xmm0
	addq $16, %rcx
	decq %rdx
.Laes_round:
	movdqu (%rcx), %xmm1
	aesenc %xmm1, %xmm0
	addq $16, %rcx
	decq %rdx
	jnz .Laes_round
	movdqu (%rcx), %xmm1
	aesenclast %xmm1, %xmm0
	movdqu %xmm0, (%r9)
	retq

.globl meh_aes_product
meh_aes_product:
	movq %rcx, %xmm0
	movq %rdx, %xmm1
	pclmulqdq $0, %xmm1, %xmm0
	movdqu %xmm0, (%r8)
	retq

.globl meh_aes_x86_available
.seh_proc meh_aes_x86_available
meh_aes_x86_available:
	pushq %rbx
	.seh_pushreg %rbx
	.seh_endprologue
	xorl %eax, %eax
	cpuid
	cmpl $1, %eax
	jb .Laes_unavailable
	movl $1, %eax
	cpuid
	movl %ecx, %eax
	andl $0x02000002, %eax
	cmpl $0x02000002, %eax
	sete %al
	movzbl %al, %eax
	jmp .Laes_check_done
.Laes_unavailable:
	xorl %eax, %eax
.Laes_check_done:
	popq %rbx
	retq
.seh_endproc

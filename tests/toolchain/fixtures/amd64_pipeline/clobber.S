.text
.globl legacy.Trace,local.Trace,registers.Trace
.type legacy.Trace,@function
.type local.Trace,@function
.type registers.Trace,@function
legacy.Trace:
local.Trace:
registers.Trace:
	movq %rsp,%r11
	andq $15,%r11
	cmpq $8,%r11
	jne .Lunaligned
	subq $8,%rsp
	call pipeline_observe@PLT
	addq $8,%rsp
	pxor %xmm0,%xmm0
	jmp .Lclobber
.globl legacy.FPPick,local.FPPick,registers.FPPick
.type legacy.FPPick,@function
.type local.FPPick,@function
.type registers.FPPick,@function
legacy.FPPick:
local.FPPick:
registers.FPPick:
	movq %rsp,%r11
	andq $15,%r11
	cmpq $8,%r11
	jne .Lunaligned
	movhlps %xmm0,%xmm4
	movq %xmm4,%r11
	testq %r11,%r11
	jne .Lunaligned
	movhlps %xmm1,%xmm4
	movq %xmm4,%r11
	testq %r11,%r11
	jne .Lunaligned
	movhlps %xmm2,%xmm4
	movq %xmm4,%r11
	testq %r11,%r11
	jne .Lunaligned
	movhlps %xmm3,%xmm4
	movq %xmm4,%r11
	testq %r11,%r11
	jne .Lunaligned
	subsd %xmm1,%xmm0
	addsd %xmm2,%xmm0
	subsd %xmm3,%xmm0
	movq $0x1234,%rax
.Lclobber:
	movq $0x1234,%rdi
	movq $0x1234,%rsi
	movq $0x1234,%rdx
	movq $0x1234,%rcx
	movq $0x1234,%r8
	movq $0x1234,%r9
	movq $0x1234,%r10
	movq $0x1234,%r11
	pxor %xmm1,%xmm1
	pxor %xmm2,%xmm2
	pxor %xmm3,%xmm3
	pxor %xmm4,%xmm4
	pxor %xmm5,%xmm5
	pxor %xmm6,%xmm6
	pxor %xmm7,%xmm7
	pxor %xmm8,%xmm8
	pxor %xmm9,%xmm9
	pxor %xmm10,%xmm10
	pxor %xmm11,%xmm11
	pxor %xmm12,%xmm12
	pxor %xmm13,%xmm13
	pxor %xmm14,%xmm14
	pxor %xmm15,%xmm15
	ret
.Lunaligned:
	ud2
.section .note.GNU-stack,"",@progbits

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

# Public narrow returns leave the unused upper bits deliberately noncanonical.
.globl legacy.RetI8,local.RetI8,registers.RetI8
.type legacy.RetI8,@function
legacy.RetI8:
.type local.RetI8,@function
local.RetI8:
.type registers.RetI8,@function
registers.RetI8:
.globl legacy.RetI16,local.RetI16,registers.RetI16
.type legacy.RetI16,@function
legacy.RetI16:
.type local.RetI16,@function
local.RetI16:
.type registers.RetI16,@function
registers.RetI16:
.globl legacy.RetI32,local.RetI32,registers.RetI32
.type legacy.RetI32,@function
legacy.RetI32:
.type local.RetI32,@function
local.RetI32:
.type registers.RetI32,@function
registers.RetI32:
.globl legacy.RetU8,local.RetU8,registers.RetU8
.type legacy.RetU8,@function
legacy.RetU8:
.type local.RetU8,@function
local.RetU8:
.type registers.RetU8,@function
registers.RetU8:
.globl legacy.RetU16,local.RetU16,registers.RetU16
.type legacy.RetU16,@function
legacy.RetU16:
.type local.RetU16,@function
local.RetU16:
.type registers.RetU16,@function
registers.RetU16:
.globl legacy.RetU32,local.RetU32,registers.RetU32
.type legacy.RetU32,@function
legacy.RetU32:
.type local.RetU32,@function
local.RetU32:
.type registers.RetU32,@function
registers.RetU32:
	movabsq $0xfedcba98fffffffd,%rax
	ret
.globl pipeline_stack_probe
.type pipeline_stack_probe,@function
pipeline_stack_probe:
	movq %rdi,%r11
	subq $24,%rsp
	movabsq $0xdeadbeef000000f9,%rax
	movq %rax,0(%rsp)
	movabsq $0xabadcafebabeffff,%rax
	movq %rax,8(%rsp)
	movl $-5,%edi
	movl $-32000,%esi
	movl $-2000000000,%edx
	movl $250,%ecx
	movl $65000,%r8d
	movl $4000000000,%r9d
	call *%r11
	addq $24,%rsp
	ret
.globl legacy.InspectU8,local.InspectU8,registers.InspectU8
.type legacy.InspectU8,@function
.type local.InspectU8,@function
.type registers.InspectU8,@function
legacy.InspectU8:
local.InspectU8:
registers.InspectU8:
	movl %edi,%eax
	ret
.section .note.GNU-stack,"",@progbits

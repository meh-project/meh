.text
.p2align 4
.globl meh_runtime_callback_address
meh_runtime_callback_address:
	cmpq $6, %rcx
	jae .Lcallback_invalid
	leaq .Lruntime_callbacks(%rip), %rax
	movq (%rax,%rcx,8), %rax
	retq
.Lcallback_invalid:
	xorl %eax, %eax
	retq

.section .rdata,"dr"
.p2align 3
.Lruntime_callbacks:
	.quad mehfn.resumeOwnedTeardown
	.quad mehfn.chanTeardownFinish
	.quad mehfn.listTeardownFinish
	.quad mehfn.mapTeardownFinish
	.quad mehfn.anyBoxTeardownFinish
	.quad mehfn.strRelease

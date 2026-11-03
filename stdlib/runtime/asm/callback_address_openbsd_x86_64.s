
// Bounded address table for cancellation-safe teardown callbacks.
.text
.p2align 4
.globl meh_runtime_callback_address
.type meh_runtime_callback_address,@function
meh_runtime_callback_address:
	cmpq $6, %rdi
	jae .Lmeh_runtime_callback_invalid
	leaq .Lmeh_runtime_callbacks(%rip), %rax
	movq (%rax,%rdi,8), %rax
	ret
.Lmeh_runtime_callback_invalid:
	xorl %eax, %eax
	ret
.size meh_runtime_callback_address, .-meh_runtime_callback_address
.section .data.rel.ro,"aw",@progbits
.p2align 3
.Lmeh_runtime_callbacks:
	.quad mehfn.resumeOwnedTeardown
	.quad mehfn.chanTeardownFinish
	.quad mehfn.listTeardownFinish
	.quad mehfn.mapTeardownFinish
	.quad mehfn.anyBoxTeardownFinish
	.quad mehfn.strRelease

.subsections_via_symbols

// Bounded address table for cancellation-safe teardown callbacks.
.text
.p2align 4
.globl _meh_runtime_callback_address
_meh_runtime_callback_address:
	cmpq $6, %rdi
	jae Lmeh_runtime_callback_invalid
	leaq Lmeh_runtime_callbacks(%rip), %rax
	movq (%rax,%rdi,8), %rax
	ret
Lmeh_runtime_callback_invalid:
	xorl %eax, %eax
	ret
.section __DATA,__const
.p2align 3
Lmeh_runtime_callbacks:
	.quad _mehfn.resumeOwnedTeardown
	.quad _mehfn.chanTeardownFinish
	.quad _mehfn.listTeardownFinish
	.quad _mehfn.mapTeardownFinish
	.quad _mehfn.anyBoxTeardownFinish
	.quad _mehfn.strRelease

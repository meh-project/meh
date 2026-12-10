.subsections_via_symbols

// Bounded address table for cancellation-safe teardown callbacks.
.text
.p2align 2
.globl _meh_runtime_callback_address
_meh_runtime_callback_address:
	cmp x0, #6
	b.hs Lmeh_runtime_callback_invalid
	adrp x1, Lmeh_runtime_callbacks@PAGE
	add x1, x1, Lmeh_runtime_callbacks@PAGEOFF
	ldr x0, [x1, x0, lsl #3]
	ret
Lmeh_runtime_callback_invalid:
	mov x0, #0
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

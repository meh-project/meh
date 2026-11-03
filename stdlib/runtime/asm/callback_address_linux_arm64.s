
// Bounded address table for cancellation-safe teardown callbacks.
.text
.p2align 2
.globl meh_runtime_callback_address
.type meh_runtime_callback_address,%function
meh_runtime_callback_address:
	cmp x0, #6
	b.hs .Lmeh_runtime_callback_invalid
	adrp x1, .Lmeh_runtime_callbacks
	add x1, x1, :lo12:.Lmeh_runtime_callbacks
	ldr x0, [x1, x0, lsl #3]
	ret
.Lmeh_runtime_callback_invalid:
	mov x0, #0
	ret
.size meh_runtime_callback_address, .-meh_runtime_callback_address
.section .data.rel.ro,"aw",%progbits
.p2align 3
.Lmeh_runtime_callbacks:
	.quad mehfn.resumeOwnedTeardown
	.quad mehfn.chanTeardownFinish
	.quad mehfn.listTeardownFinish
	.quad mehfn.mapTeardownFinish
	.quad mehfn.anyBoxTeardownFinish
	.quad mehfn.strRelease

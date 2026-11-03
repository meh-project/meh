.text
.globl _check_stack_registers
_check_stack_registers:
	stp x29, x30, [sp, #-32]!
	stp x25, x26, [sp, #16]
	mov x25, #0x25
	mov x26, #0x26
	blr x3
	cmp x25, #0x25
	cset w0, ne
	cmp x26, #0x26
	cset w1, ne
	orr w0, w0, w1
	ldp x25, x26, [sp, #16]
	ldp x29, x30, [sp], #32
	ret

.text
.globl _main
.p2align 2
_main:
	stp x29, x30, [sp, #-16]!
	mov x29, sp
	mov x0, x1
	bl _tool_run
	ldp x29, x30, [sp], #16
	ret

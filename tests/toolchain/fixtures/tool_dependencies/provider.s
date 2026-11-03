.text
.globl _provider_run
.p2align 2
_provider_run:
	stp x29, x30, [sp, #-16]!
	mov x29, sp
	adrp x0, Lgeneration@PAGE
	add x0, x0, Lgeneration@PAGEOFF
	bl _puts
	mov w0, #0
	ldp x29, x30, [sp], #16
	ret

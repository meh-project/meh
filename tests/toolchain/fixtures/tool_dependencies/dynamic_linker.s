.text
.globl _main
.p2align 2
_main:
	stp x29, x30, [sp, #-48]!
	mov x29, sp
	stp x19, x20, [sp, #16]
	str x21, [sp, #32]
	mov x21, x1
	adrp x0, Llibrary@PAGE
	add x0, x0, Llibrary@PAGEOFF
	mov w1, #2
	bl _dlopen
	cbz x0, Lerror
	mov x19, x0
	adrp x1, Lsymbol@PAGE
	add x1, x1, Lsymbol@PAGEOFF
	bl _dlsym
	cbz x0, Lerror
	mov x8, x0
	mov x0, x21
	blr x8
	mov w20, w0
	mov x0, x19
	bl _dlclose
	mov w0, w20
	b Lreturn
Lerror:
	mov w0, #127
Lreturn:
	ldr x21, [sp, #32]
	ldp x19, x20, [sp, #16]
	ldp x29, x30, [sp], #48
	ret
.cstring
Lsymbol:
.asciz "tool_run"

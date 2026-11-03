.text
.globl _tool_run
.p2align 2
_tool_run:
	stp x29, x30, [sp, #-16]!
	mov x29, sp
Largument:
	ldr x1, [x0], #8
	cbz x1, Lerror
	ldrb w8, [x1]
	cmp w8, #'-'
	b.ne Largument
	ldrb w8, [x1, #1]
	cmp w8, #'o'
	b.ne Largument
	ldrb w8, [x1, #2]
	cbnz w8, Largument
	ldr x1, [x0]
	cbz x1, Lerror
	adrp x0, Limage@PAGE
	add x0, x0, Limage@PAGEOFF
	mov x2, #0
	mov w3, #10 // COPYFILE_DATA | COPYFILE_STAT
	bl _copyfile
	b Lreturn
Lerror:
	mov w0, #127
Lreturn:
	ldp x29, x30, [sp], #16
	ret

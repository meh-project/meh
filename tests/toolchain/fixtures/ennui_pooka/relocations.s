.text
.p2align 2
.globl Entry
.type Entry, %function
Entry:
	bl Helper
	b Helper+4
	adrp x1, Helper+4096
	add x1, x1, :lo12:Helper-8
	ldrb w2, [x1, :lo12:payload]
	ldrh w2, [x1, :lo12:payload+2]
	ldr w2, [x1, :lo12:payload+4]
	ldr x2, [x1, :lo12:payload+8]
	ldr q0, [x1, :lo12:payload+16]
	b.ne Helper+4
	cbnz x9, Helper
	adr x3, Helper-4
	ret
.size Entry, .-Entry
.globl Helper
.type Helper, %function
Helper:
	mov x0, #42
	ret
.size Helper, .-Helper
.data
.p2align 4
.globl payload
payload:
	.quad Helper-8
	.quad External+16
	.quad Weak
.weak Weak
.globl AllBits
.set AllBits, 0xffffffffffffffff
.bss
.p2align 4
storage:
	.space 32
.section .rodata
.p2align 0
constant:
	.byte 1, 2, 3, 4, 5

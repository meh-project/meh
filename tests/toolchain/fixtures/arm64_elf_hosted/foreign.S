.text
.globl hosted_bool
.type hosted_bool,%function
hosted_bool:
	cmp x7, #8
	b.ne 1f
	ldrb w9, [sp]
	ldrb w10, [sp, #8]
	cbnz w9, 1f
	cmp w10, #1
	b.ne 1f
	mov x0, #0x101
	ret
1:
	mov x0, #0x100
	ret
.section .note.GNU-stack,"",%progbits

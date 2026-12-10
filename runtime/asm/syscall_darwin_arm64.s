.text
.globl _meh_syscall6
_meh_syscall6:
	sub sp, sp, #16
	str x19, [sp, #8]
	mov x15, x0
	cmp x15, #42
	b.ne 4f
	mov x19, x1
4:
	mov x0, x1
	mov x1, x2
	mov x2, x3
	mov x3, x4
	mov x4, x5
	mov x5, x6
	cmp x15, #2
	b.ne 5f
	// Darwin fork reports the child path through x1. Prime the register as
	// required by XNU before trapping, then normalise the child result below.
	mov x1, #1
5:
	mov w16, #0x0000
	movk w16, #0x0200, lsl #16
	add x16, x16, x15
	svc #0x80
	b.cs 2f
	cmp x15, #42
	b.ne 3f
	str w0, [x19]
	str w1, [x19, #4]
	mov x0, #0
	b 1f
	3:
	cmp x15, #2
	b.ne 1f
	cbz x1, 1f
	mov x0, #0
	b 1f
2:
	neg x0, x0
1:
	ldr x19, [sp, #8]
	add sp, sp, #16
	ret

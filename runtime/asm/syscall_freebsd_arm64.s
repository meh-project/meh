.text
.globl meh_syscall6
.type meh_syscall6,%function
meh_syscall6:
	// FreeBSD arm64 places the syscall number in x8 and arguments in x0-x5.
	// The public Meh helper already uses that argument order.
	mov x8, x0
	mov x0, x1
	mov x1, x2
	mov x2, x3
	mov x3, x4
	mov x4, x5
	mov x5, x6
	svc #0
	// FreeBSD returns errno in x0 with the carry flag set on failure.
	// Normalise failures to the negative-error convention used by Meh.
	b.cc 1f
	neg x0, x0
1:
	ret
.size meh_syscall6, .-meh_syscall6

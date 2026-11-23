.text
.globl meh_syscall6
.type meh_syscall6,%function
meh_syscall6:
	// NetBSD uses SVC's immediate for fixed calls and x17 for SVC #0.
	mov x17, x0
	mov x0, x1
	mov x1, x2
	mov x2, x3
	mov x3, x4
	mov x4, x5
	mov x5, x6
	cmp x17, #197	// mmap has a pad before its offset.
	b.ne 1f
	mov x6, x5
	mov x5, #0
	b 2f
1:
	cmp x17, #199	// lseek has a pad before its offset.
	b.ne 2f
	mov x3, x2
	mov x2, x1
	mov x1, #0
2:
	svc #0
	// NetBSD returns errno in x0 with the carry flag set on failure.
	// Normalise failures to the negative-error convention used by Meh.
	b.cc 3f
	neg x0, x0
3:
	ret
.size meh_syscall6, .-meh_syscall6

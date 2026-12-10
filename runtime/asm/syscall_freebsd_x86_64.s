.text
.globl meh_syscall6
.globl meh.amd64.syscall6
.type meh_syscall6,@function
.type meh.amd64.syscall6,@function
meh.amd64.syscall6:
meh_syscall6:
	// The Meh ABI supplies number,a0..a5 in the normal six registers and
	// one stack slot. FreeBSD's syscall ABI uses r10 for its fourth argument.
	movq %rdi, %rax
	movq %rsi, %rdi
	movq %rdx, %rsi
	movq %rcx, %rdx
	movq %r8, %r10
	movq %r9, %r8
	movq 8(%rsp), %r9
	syscall
	jnc 1f
	negq %rax
1:
	retq
.size meh_syscall6, .-meh_syscall6
.size meh.amd64.syscall6, .-meh.amd64.syscall6

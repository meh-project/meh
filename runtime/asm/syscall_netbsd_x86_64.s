.text
.globl meh_syscall6
.globl meh.amd64.syscall6
.type meh_syscall6,@function
.type meh.amd64.syscall6,@function
meh.amd64.syscall6:
meh_syscall6:
	// The Meh ABI supplies number,a0..a5 in the normal six registers and
	// one stack slot. NetBSD's syscall ABI uses r10 for its fourth argument.
	// mmap(2) has a padded sixth argument, so its seventh argument remains in
	// the incoming stack slot. lseek(2) has the same padding between fd and
	// offset; handle both layouts without changing the public six-argument ABI.
	cmpq $197, %rdi
	je .Lmmap
	cmpq $199, %rdi
	je .Llseek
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
.Lmmap:
	movq %rdi, %rax
	movq %rsi, %rdi
	movq %rdx, %rsi
	movq %rcx, %rdx
	movq %r8, %r10
	movq %r9, %r8
	xorl %r9d, %r9d
	syscall
	jnc 2f
	negq %rax
2:
	retq
.Llseek:
	movq %rdi, %rax
	movq %rsi, %rdi
	movq %rcx, %r10
	xorl %esi, %esi
	syscall
	jnc 3f
	negq %rax
3:
	retq
.size meh_syscall6, .-meh_syscall6
.size meh.amd64.syscall6, .-meh.amd64.syscall6

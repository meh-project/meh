.text
.globl _meh_syscall6
.globl _meh.amd64.syscall6
_meh.amd64.syscall6:
_meh_syscall6:
	subq $24, %rsp
	movq %rdi, %rax
	movq %rdi, (%rsp)
	movq %rsi, 8(%rsp)
	movq %r12, 16(%rsp)
	orq $0x2000000, %rax
	movq %rsi, %rdi
	movq %rdx, %rsi
	movq %rcx, %rdx
	movq %r8, %r10
	movq %r9, %r8
	movq 32(%rsp), %r9
	syscall
	movq (%rsp), %r11
	movq 8(%rsp), %r12
	movq 16(%rsp), %r10
	// Preserve the kernel's carry flag until the error branch below.
	leaq 24(%rsp), %rsp
	jc 2f
	cmpq $42, %r11
	jne 3f
	movl %eax, (%r12)
	movl %edx, 4(%r12)
	xorq %rax, %rax
	jmp 1f
	3:
	cmpq $2, %r11
	jne 1f
	testl %edx, %edx
	je 1f
	xorq %rax, %rax
	jmp 1f
2:
	negq %rax
1:
	movq %r10, %r12
	ret

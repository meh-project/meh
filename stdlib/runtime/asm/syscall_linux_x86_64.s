.text
.globl meh_syscall6
.globl meh.amd64.syscall6
.type meh_syscall6,@function
.type meh.amd64.syscall6,@function
meh.amd64.syscall6:
meh_syscall6:
	movq %rdi, %rax
	movq %rsi, %rdi
	movq %rdx, %rsi
	movq %rcx, %rdx
	movq %r8, %r10
	movq %r9, %r8
	movq 8(%rsp), %r9
	syscall
	ret
.size meh.amd64.syscall6, .-meh.amd64.syscall6

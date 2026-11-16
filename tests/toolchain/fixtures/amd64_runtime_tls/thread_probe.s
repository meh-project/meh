.text
.globl thread_on_stack
thread_on_stack:
	pushq %rbp
	movq %rsp, %rbp
	pushq %rbx
	subq $8, %rsp
	movq %rsp, %rbx
	movq %rsp, 48(%rcx)
	movq %rsi, %rax
	movq %rdi, %rsp
	andq $-16, %rsp
	movq %rdx, %rdi
	callq *%rax
	movq %rbx, %rsp
	addq $8, %rsp
	popq %rbx
	popq %rbp
	retq
.section .note.GNU-stack,"",@progbits

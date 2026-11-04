.text
.globl leaf.Flag
.type leaf.Flag,@function
leaf.Flag:
	movabsq $0xdeadbeef00000000, %rax
	andl $1, %edi
	orq %rdi, %rax
	ret
.globl leaf.Weighted
.type leaf.Weighted,@function
leaf.Weighted:
	movq %rsp, %r10
	andq $15, %r10
	cmpq $8, %r10
	jne 1f
	jmp weighted_expected
1:
	movq $-1, %rax
	ret
.section .note.GNU-stack,"",@progbits
.text
.globl leaf.Trace
.type leaf.Trace,@function
leaf.Trace:
	movq %rsp, %r10
	andq $15, %r10
	cmpq $8, %r10
	jne 1f
	jmp trace_expected
1:
	movq $-1, %rax
	ret

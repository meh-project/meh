#ifdef __APPLE__
#define ENTRY _dirty_flag
#ifndef LEAF_FLAG_SYMBOL
#define LEAF_FLAG_SYMBOL _leaf.CallFlag
#endif
#else
#define ENTRY dirty_flag
#ifndef LEAF_FLAG_SYMBOL
#define LEAF_FLAG_SYMBOL leaf.CallFlag
#endif
#endif
.text
.globl ENTRY
ENTRY:
	pushq %rbp
	pushq %rbx
	pushq %r12
	pushq %r13
	pushq %r14
	pushq %r15
	subq $8, %rsp
	movabsq $0x123456789abcdef, %rbp
	movq %rbp, %rbx
	movq %rbp, %r12
	movq %rbp, %r13
	movq %rbp, %r14
	movq %rbp, %r15
	call LEAF_FLAG_SYMBOL
	andq $1, %rax
	movabsq $0x123456789abcdef, %r11
	cmpq %r11, %rbp
	jne 1f
	cmpq %r11, %rbx
	jne 1f
	cmpq %r11, %r12
	jne 1f
	cmpq %r11, %r13
	jne 1f
	cmpq %r11, %r14
	jne 1f
	cmpq %r11, %r15
	jne 1f
	jmp 2f
1:
	movq $-1, %rax
2:
	addq $8, %rsp
	popq %r15
	popq %r14
	popq %r13
	popq %r12
	popq %rbx
	popq %rbp
	ret
#ifndef __APPLE__
.section .note.GNU-stack,"",@progbits
#endif

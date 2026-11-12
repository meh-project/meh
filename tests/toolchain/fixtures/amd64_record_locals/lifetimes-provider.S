.section .bss
.p2align 3
saved_nested:
.zero 8
.text
.globl CConsume
.type CConsume,@function
CConsume:
	xorl %eax,%eax
	ret
.size CConsume,.-CConsume
.globl CMakeNested
.type CMakeNested,@function
CMakeNested:
	movq %rdi,saved_nested(%rip)
	movq $11,0(%rdi)
	movq $17,8(%rdi)
	movq $23,16(%rdi)
	movq $31,24(%rdi)
	movq %rdi,%rax
	ret
.size CMakeNested,.-CMakeNested
.globl CSavedNested
.type CSavedNested,@function
CSavedNested:
	movq saved_nested(%rip),%rax
	ret
.size CSavedNested,.-CSavedNested
.section .note.GNU-stack,"",@progbits

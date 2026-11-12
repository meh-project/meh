.section __DATA,__data
.p2align 3
saved_nested:
.zero 8
.text
.globl _CConsume
_CConsume:
	xorl %eax,%eax
	ret
.globl _CMakeNested
_CMakeNested:
	movq %rdi,saved_nested(%rip)
	movq $11,0(%rdi)
	movq $17,8(%rdi)
	movq $23,16(%rdi)
	movq $31,24(%rdi)
	movq %rdi,%rax
	ret
.globl _CSavedNested
_CSavedNested:
	movq saved_nested(%rip),%rax
	ret

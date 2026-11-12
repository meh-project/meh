.section __DATA,__data
.p2align 3
saved_flags:
.zero 8
.text
.globl _CMakeFlags
_CMakeFlags:
	movq %rdi,saved_flags(%rip)
	movq $1,0(%rdi)
	movabsq $0x3ff0000000400000,%rdx
	movq %rdx,8(%rdi)
	movq $515,16(%rdi)
	movq %rdi,%rax
	ret
.globl _CSavedFlags
_CSavedFlags:
	movq saved_flags(%rip),%rax
	ret

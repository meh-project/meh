.section .bss
.p2align 3
saved_flags:
.zero 8
.text
.globl CMakeFlags
.type CMakeFlags,@function
CMakeFlags:
	movq %rdi,saved_flags(%rip)
	movq $1,0(%rdi)
	movabsq $0x3ff0000000400000,%rdx
	movq %rdx,8(%rdi)
	movq $515,16(%rdi)
	movq %rdi,%rax
	ret
.size CMakeFlags,.-CMakeFlags
.globl CSavedFlags
.type CSavedFlags,@function
CSavedFlags:
	movq saved_flags(%rip),%rax
	ret
.size CSavedFlags,.-CSavedFlags
.section .note.GNU-stack,"",@progbits

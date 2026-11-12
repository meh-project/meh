.section .bss
.p2align 3
saved_result:
.zero 8
.text
.globl CMakeSeed
.type CMakeSeed,@function
CMakeSeed:
	movq %rdi,saved_result(%rip)
	movq %rsi,0(%rdi)
	movq $23,8(%rdi)
	movq $31,16(%rdi)
	movq %rdi,%rax
	ret
.size CMakeSeed,.-CMakeSeed
.globl CSaved
.type CSaved,@function
CSaved:
	movq saved_result(%rip),%rax
	ret
.size CSaved,.-CSaved
.globl CMakeMixed
.type CMakeMixed,@function
CMakeMixed:
	movabsq $0x3ff0000000400000,%rdx
	movq %rdx,%xmm0
	movq $515,%rax
	ret
.size CMakeMixed,.-CMakeMixed
.section .note.GNU-stack,"",@progbits

.section __DATA,__data
.p2align 3
saved_result:
.zero 8
.text
.globl _CMakeSeed
_CMakeSeed:
	movq %rdi,saved_result(%rip)
	movq %rsi,0(%rdi)
	movq $23,8(%rdi)
	movq $31,16(%rdi)
	movq %rdi,%rax
	ret
.globl _CSaved
_CSaved:
	movq saved_result(%rip),%rax
	ret
.globl _CMakeMixed
_CMakeMixed:
	movabsq $0x3ff0000000400000,%rdx
	movq %rdx,%xmm0
	movq $515,%rax
	ret

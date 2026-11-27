.text
.globl meh_windows_descriptor_table
meh_windows_descriptor_table:
	leaq windows_descriptor_table(%rip), %rax
	retq

.data
.p2align 3
windows_descriptor_table:
	.quad 0, 0, 0

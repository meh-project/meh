.text
.globl meh_windows_child_table
meh_windows_child_table:
	leaq windows_child_table(%rip), %rax
	retq

.data
.p2align 3
# SRW lock, list head, and exit-code scratch protected by the lock.
windows_child_table:
	.quad 0, 0, 0

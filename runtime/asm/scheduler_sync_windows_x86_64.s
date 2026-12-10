.text
.globl meh_windows_scheduler_sync_address
meh_windows_scheduler_sync_address:
	leaq scheduler_sync_state(%rip), %rax
	retq

.data
.p2align 3
scheduler_sync_state:
	.quad 0, 0

.text
.globl meh_windows_winsock_state
meh_windows_winsock_state:
	leaq windows_winsock_state(%rip), %rax
	retq

.data
.p2align 3
# SRW lock followed by the Winsock 2.2 initialisation flag.
windows_winsock_state:
	.quad 0, 0

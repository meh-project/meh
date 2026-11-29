.text
.globl input_address
input_address:
	leaq input_data(%rip), %rax
	retq

.section .rdata,"dr"
input_data:
	.ascii "IFF64BITFORM    "
	.quad 9
	.ascii "EXAMPLE "
	.byte 73

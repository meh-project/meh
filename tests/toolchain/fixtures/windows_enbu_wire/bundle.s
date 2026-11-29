.text
.globl bundle_address
bundle_address:
	leaq bundle_data(%rip), %rax
	retq
.globl invalid_name_address
invalid_name_address:
	leaq invalid_name(%rip), %rax
	retq

.section .rdata,"dr"
bundle_data:
	.ascii "IFF64BITFORM    "
	.quad 31
	.ascii "ENBUNDLEDATA    "
	.quad 7
	# Counted name "日A" followed by one payload byte.
	.byte 4,0,0xe6,0x97,0xa5,0x41,73
invalid_name:
	.byte 0xc0,0xaf,0x41,0x41

.text
.globl meh_crc32_ieee_available_native
meh_crc32_ieee_available_native:
	# The software IEEE provider is safe on every amd64 CPU.
	movl $1, %eax
	retq

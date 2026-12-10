.text
.globl meh_crc32_ieee_available_native
.type meh_crc32_ieee_available_native,@function
meh_crc32_ieee_available_native:
	movl $1, %eax
	retq
.size meh_crc32_ieee_available_native, .-meh_crc32_ieee_available_native

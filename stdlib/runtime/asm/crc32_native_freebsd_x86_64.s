.text
.globl meh_crc32_ieee_native
.type meh_crc32_ieee_native,@function
meh_crc32_ieee_native:
	movl $-1, %eax
	testq %rsi, %rsi
	je 3f
1:
	movzbl (%rdi), %ecx
	xorl %ecx, %eax
	movl $8, %ecx
2:
	movl %eax, %edx
	andl $1, %edx
	negl %edx
	shrl $1, %eax
	andl $0xedb88320, %edx
	xorl %edx, %eax
	decl %ecx
	jnz 2b
	incq %rdi
	decq %rsi
	jnz 1b
3:
	notl %eax
	cltq
	retq
.size meh_crc32_ieee_native, .-meh_crc32_ieee_native

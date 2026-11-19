.text
.globl meh_crc32_ieee_update_native
.type meh_crc32_ieee_update_native,@function
meh_crc32_ieee_update_native:
	movl %edx, %eax
	testq %rsi, %rsi
	jle 4f
	testq %rdi, %rdi
	je 4f
1:
	movzbl (%rdi), %ecx
	xorl %ecx, %eax
	movl $8, %ecx
2:
	movl %eax, %r8d
	andl $1, %r8d
	negl %r8d
	shrl $1, %eax
	andl $0xedb88320, %r8d
	xorl %r8d, %eax
	decl %ecx
	jnz 2b
	incq %rdi
	decq %rsi
	jnz 1b
4:
	retq
.size meh_crc32_ieee_update_native, .-meh_crc32_ieee_update_native

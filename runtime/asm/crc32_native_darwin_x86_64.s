.text
.globl _meh_crc32_ieee_native
_meh_crc32_ieee_native:
	testq %rsi, %rsi
	jle 3f
	testq %rdi, %rdi
	je 3f
	# SSE4.2 CRC32 computes Castagnoli, not the IEEE polynomial.
	movl $-1, %eax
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
	notl %eax
	retq
3:
	xorl %eax, %eax
	retq

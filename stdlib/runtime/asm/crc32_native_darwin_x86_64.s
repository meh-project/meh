.text
.globl _meh_crc32_ieee_native
_meh_crc32_ieee_native:
	testq %rsi, %rsi
	je 2f
	testq %rdi, %rdi
	je 2f
	movl $-1, %eax
1:
	cmpq $8, %rsi
	jb 3f
	crc32q (%rdi), %rax
	addq $8, %rdi
	subq $8, %rsi
	jmp 1b
3:
	testq %rsi, %rsi
	je 4f
	crc32b (%rdi), %eax
	incq %rdi
	decq %rsi
	jne 3b
4:
	notl %eax
	ret
2:
	xorl %eax, %eax
	ret

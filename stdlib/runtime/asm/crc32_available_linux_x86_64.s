.text
.globl meh_crc32_ieee_available_native
meh_crc32_ieee_available_native:
	pushq %rbx
	movl $1, %eax
	xorl %ecx, %ecx
	cpuid
	btl $20, %ecx
	setc %al
	movzbl %al, %eax
	popq %rbx
	ret

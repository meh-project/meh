.text
.globl meh_crc32_ieee_available_native
meh_crc32_ieee_available_native:
	movl $1, %eax
	retq

.globl meh_crc32_ieee_native
meh_crc32_ieee_native:
	movl $-1, %eax
	movl $1, %r11d
	jmp .Lcrc_range

.globl meh_crc32_ieee_update_native
meh_crc32_ieee_update_native:
	movl %r8d, %eax
	xorl %r11d, %r11d
.Lcrc_range:
	testq %rdx, %rdx
	jle .Lcrc_done
	testq %rcx, %rcx
	je .Lcrc_done
	# IEEE uses the reflected polynomial 0xedb88320.
.Lcrc_byte:
	movzbl (%rcx), %r8d
	xorl %r8d, %eax
	movl $8, %r9d
.Lcrc_bit:
	movl %eax, %r10d
	andl $1, %r10d
	negl %r10d
	shrl $1, %eax
	andl $0xedb88320, %r10d
	xorl %r10d, %eax
	decl %r9d
	jnz .Lcrc_bit
	incq %rcx
	decq %rdx
	jnz .Lcrc_byte
.Lcrc_done:
	testl %r11d, %r11d
	je .Lcrc_return
	notl %eax
.Lcrc_return:
	retq

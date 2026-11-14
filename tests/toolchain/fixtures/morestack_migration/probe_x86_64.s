.text
.globl _probe
_probe:
	push %rbp
	mov %rsp, %rbp
	push %rbx
	push %r12
	push %r13
	push %r14
	push %r15
	sub $8, %rsp
	mov %rsp, _original_sp(%rip)
	movq $0x11223344, (%rsp)
	mov $0x111, %rdi
	mov $0x222, %rsi
	mov $0x333, %rdx
	mov $0x444, %rcx
	mov $0x555, %r8
	mov $0x666, %r9
	mov $0x777, %rbx
	mov $0x888, %r15
	mov $0x999, %r12
	mov $0xaaa, %r13
	mov $0xbbb, %r14
	call _meh_morestack
	xor %eax, %eax
	cmp $0x111, %rdi
	je 1f
	or $1, %eax
1:
	cmp $0x222, %rsi
	je 2f
	or $2, %eax
2:
	cmp $0x333, %rdx
	je 3f
	or $4, %eax
3:
	cmp $0x444, %rcx
	je 4f
	or $8, %eax
4:
	cmp $0x555, %r8
	je 5f
	or $16, %eax
5:
	cmp $0x666, %r9
	je 6f
	or $32, %eax
6:
	cmp $0x777, %rbx
	je 7f
	or $64, %eax
7:
	cmp _expected_sp(%rip), %rsp
	je 8f
	or $128, %eax
8:
	cmp _expected_fp(%rip), %rbp
	je 9f
	or $256, %eax
9:
	cmpq $0x11223344, (%rsp)
	je 10f
	or $512, %eax
10:
	cmp $0x999, %r12
	je 11f
	or $1024, %eax
11:
	cmp $0xaaa, %r13
	je 12f
	or $2048, %eax
12:
	cmp $0xbbb, %r14
	je 13f
	or $4096, %eax
13:
	// Darwin reserves R15 for the stack limit; Linux keeps it in TLS.
.ifdef MEH_LINUX_TLS
	cmp $0x888, %r15
	je 14f
	or $8192, %eax
14:
.endif
	mov _original_sp(%rip), %rsp
	add $8, %rsp
	pop %r15
	pop %r14
	pop %r13
	pop %r12
	pop %rbx
	pop %rbp
	ret

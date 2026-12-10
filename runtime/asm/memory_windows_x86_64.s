.text
.globl meh_memzero_bytes
meh_memzero_bytes:
	xorl %eax, %eax
.Lzero_words:
	cmpq $8, %rdx
	jb .Lzero_bytes
	movq %rax, (%rcx)
	addq $8, %rcx
	subq $8, %rdx
	jmp .Lzero_words
.Lzero_bytes:
	testq %rdx, %rdx
	je .Lzero_done
	decq %rdx
	movb %al, (%rcx,%rdx)
	jmp .Lzero_bytes
.Lzero_done:
	retq

.globl meh_memmove_bytes
meh_memmove_bytes:
	cmpq %rdx, %rcx
	je .Lmove_done
	ja .Lmove_backward
.Lmove_forward:
	cmpq $8, %r8
	jb .Lforward_bytes
	movq (%rdx), %rax
	movq %rax, (%rcx)
	addq $8, %rdx
	addq $8, %rcx
	subq $8, %r8
	jmp .Lmove_forward
.Lforward_bytes:
	testq %r8, %r8
	je .Lmove_done
	movzbl (%rdx), %eax
	movb %al, (%rcx)
	incq %rdx
	incq %rcx
	decq %r8
	jmp .Lforward_bytes
.Lmove_backward:
	cmpq $8, %r8
	jb .Lbackward_bytes
	subq $8, %r8
	movq (%rdx,%r8), %rax
	movq %rax, (%rcx,%r8)
	jmp .Lmove_backward
.Lbackward_bytes:
	testq %r8, %r8
	je .Lmove_done
	decq %r8
	movzbl (%rdx,%r8), %eax
	movb %al, (%rcx,%r8)
	jmp .Lbackward_bytes
.Lmove_done:
	retq

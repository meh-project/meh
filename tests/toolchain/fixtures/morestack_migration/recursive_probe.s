.text
.globl run_moving
.type run_moving,@function
run_moving:
	push %rbp
	push %rbx
	push %r12
	push %r13
	push %r14
	push %r15
	mov %rsp, host_sp(%rip)
	mov %rdi, moving_depth(%rip)
	mov %rsi, moving_bait(%rip)
	mov %rdx, moving_mode(%rip)
	mov moving_top(%rip), %rsp
.ifdef FRAME_ROOTS_CONTROL
	sub $64, %rsp
.endif
	xor %ebp, %ebp
.ifdef FRAME_ROOTS_CONTROL
	cmpq $2, moving_mode(%rip)
	je 3f
	cmpq $3, moving_mode(%rip)
	je 4f
	cmpq $4, moving_mode(%rip)
	je 5f
.endif
	cmpq $0, moving_mode(%rip)
	jne 1f
	sub $16, %rsp
	movq $6, (%rsp)
	movq $7, 8(%rsp)
	mov $1, %rsi
	mov $2, %rdx
	mov $3, %rcx
	mov $4, %r8
	mov $5, %r9
	movabs $0x3ff0000000000000, %rax
	movq %rax, %xmm0
	movabs $0x4000000000000000, %rax
	movq %rax, %xmm1
	movabs $0x4008000000000000, %rax
	movq %rax, %xmm2
	call recursion.Recur
	jmp 2f
1:
	mov moving_bait(%rip), %rsi
	call recursion.BitRecur
.ifdef FRAME_ROOTS_CONTROL
	jmp 2f
3:
	mov moving_cell(%rip), %rsi
	mov moving_bait(%rip), %rdx
	call recursion.Borrowed
	jmp 2f
4:
	sub $32, %rsp
	mov moving_cell(%rip), %rax
	mov %rax, (%rsp)
	mov moving_depth(%rip), %rax
	mov %rax, 8(%rsp)
	mov moving_bait(%rip), %rax
	mov %rax, 16(%rsp)
	mov $1, %rdi
	mov $2, %rsi
	mov $3, %rdx
	mov $4, %rcx
	mov $5, %r8
	mov $6, %r9
	call recursion.BorrowedStack
	jmp 2f
5:
	mov moving_cell(%rip), %rsi
	movabs $0x3fe0000000000000, %rax
	movq %rax, %xmm0
	movabs $0x3ff4000000000000, %rax
	movq %rax, %xmm1
	call recursion.BorrowedFloat
	movq %xmm0, %rax
.endif
2:
	mov host_sp(%rip), %rsp
	pop %r15
	pop %r14
	pop %r13
	pop %r12
	pop %rbx
	pop %rbp
	ret
.size run_moving,.-run_moving

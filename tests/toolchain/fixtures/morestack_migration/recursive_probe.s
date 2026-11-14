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
	xor %ebp, %ebp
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

.text
.globl meh_windows_control_state
meh_windows_control_state:
	leaq windows_control_state(%rip), %rax
	retq

.globl meh_windows_control_callback_address
meh_windows_control_callback_address:
	leaq meh_windows_control_callback(%rip), %rax
	retq

# HandlerRoutine runs on a system thread. The queue uses only native storage
# and the SRW lock, without entering the managed runtime or its scheduler.
.globl meh_windows_control_callback
.seh_proc meh_windows_control_callback
meh_windows_control_callback:
	subq $56, %rsp
	.seh_stackalloc 56
	.seh_endprologue
	xorl %eax, %eax
	cmpl $1, %ecx
	ja .Lcontrol_return
	movl %ecx, 40(%rsp)
	leaq windows_control_state(%rip), %rcx
	callq AcquireSRWLockExclusive
	leaq windows_control_state(%rip), %rcx
	movl 40(%rsp), %edx
	movl 8(%rcx,%rdx,4), %eax
	testl %eax, %eax
	jz .Lcontrol_unlock
	cmpl $1, %eax
	jne .Lcontrol_handled
	movl 28(%rcx), %eax
	cmpl $64, %eax
	je .Lcontrol_drop
	movl 24(%rcx), %r8d
	addl %eax, %r8d
	andl $63, %r8d
	movl $2, %r9d
	testl %edx, %edx
	jz .Lcontrol_store
	movl $21, %r9d
.Lcontrol_store:
	movl %r9d, 40(%rcx,%r8,4)
	incl 28(%rcx)
	jmp .Lcontrol_handled
.Lcontrol_drop:
	cmpl $-1, 32(%rcx)
	je .Lcontrol_handled
	incl 32(%rcx)
.Lcontrol_handled:
	movl $1, %eax
.Lcontrol_unlock:
	movl %eax, 48(%rsp)
	callq ReleaseSRWLockExclusive
	movl 48(%rsp), %eax
.Lcontrol_return:
	addq $56, %rsp
	retq
.seh_endproc

.data
.p2align 3
windows_control_state:
	.quad 0
	# Active modes, saved modes, head, count, dropped and installed.
	.long 0, 0, 0, 0, 0, 0, 0, 0
	.zero 256

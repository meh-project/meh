.text
.globl meh_windows_profile_worker_address
meh_windows_profile_worker_address:
	leaq mehfn.profileWindowsWorker(%rip), %rax
	retq

.globl meh_windows_profile_lock_address
meh_windows_profile_lock_address:
	leaq profile_lock(%rip), %rax
	retq

.globl meh_windows_profile_pc
.seh_proc meh_windows_profile_pc
meh_windows_profile_pc:
	# 32-byte Win64 call area, two saved words and a 16-byte aligned CONTEXT.
	subq $1288, %rsp
	.seh_stackalloc 1288
	.seh_endprologue
	movq %rcx, 32(%rsp)
	movq $0, 40(%rsp)
	callq SuspendThread
	cmpl $-1, %eax
	je .Lprofile_return
	testl %eax, %eax
	jnz .Lprofile_resume
	leaq 48(%rsp), %rdx
	movl $0x100001, 48(%rdx) # CONTEXT_AMD64 | CONTEXT_CONTROL
	movq 32(%rsp), %rcx
	callq GetThreadContext
	testl %eax, %eax
	jz .Lprofile_resume
	movq 296(%rsp), %rax # CONTEXT.Rip
	movq %rax, 40(%rsp)
.Lprofile_resume:
	movq 32(%rsp), %rcx
	callq ResumeThread
	cmpl $-1, %eax
	je .Lprofile_return
	movq 40(%rsp), %rax
	jmp .Lprofile_done
.Lprofile_return:
	xorl %eax, %eax
.Lprofile_done:
	addq $1288, %rsp
	retq
.seh_endproc

.data
.p2align 3
profile_lock:
	.quad 0

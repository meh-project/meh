.text
.globl meh_native_page_size
meh_native_page_size:
	# Windows AMD64 uses 4 KiB hardware pages. Its allocation granularity
	# is separate and applies to reservation addresses.
	movl $4096, %eax
	retq

.globl meh_native_processor_count
.seh_proc meh_native_processor_count
meh_native_processor_count:
	subq $40, %rsp
	.seh_stackalloc 40
	.seh_endprologue
	movl $65535, %ecx
	callq GetActiveProcessorCount
	movl %eax, %eax
	addq $40, %rsp
	retq
.seh_endproc

.globl meh_native_thread_id
.seh_proc meh_native_thread_id
meh_native_thread_id:
	subq $40, %rsp
	.seh_stackalloc 40
	.seh_endprologue
	callq GetCurrentThreadId
	movl %eax, %eax
	addq $40, %rsp
	retq
.seh_endproc

.globl sched_yield
.seh_proc sched_yield
sched_yield:
	subq $40, %rsp
	.seh_stackalloc 40
	.seh_endprologue
	xorl %ecx, %ecx
	callq Sleep
	xorl %eax, %eax
	addq $40, %rsp
	retq
.seh_endproc

.globl meh_native_thread_create
.seh_proc meh_native_thread_create
meh_native_thread_create:
	subq $88, %rsp
	.seh_stackalloc 88
	.seh_endprologue
	testq %rcx, %rcx
	jz .Lcreate_invalid
	movq $0, (%rcx)
	testq %rdx, %rdx
	jnz .Lcreate_invalid
	testq %r8, %r8
	jz .Lcreate_invalid
	movq %rcx, 48(%rsp)
	movq %r8, 56(%rsp)
	movq %r9, 64(%rsp)

	# Keep the handle, callback, argument and full-width result together.
	xorl %ecx, %ecx
	movl $32, %edx
	movl $0x3000, %r8d
	movl $4, %r9d
	callq VirtualAlloc
	testq %rax, %rax
	jz .Lcreate_failed
	movq %rax, 72(%rsp)
	movq 56(%rsp), %rdx
	movq %rdx, 8(%rax)
	movq 64(%rsp), %rdx
	movq %rdx, 16(%rax)

	xorl %ecx, %ecx
	xorl %edx, %edx
	leaq windows_thread_entry(%rip), %r8
	movq %rax, %r9
	movq $0, 32(%rsp)
	movq $0, 40(%rsp)
	callq CreateThread
	movq 72(%rsp), %rcx
	testq %rax, %rax
	jz .Lcreate_release
	movq %rax, (%rcx)
	movq 48(%rsp), %rdx
	movq %rcx, (%rdx)
	xorl %eax, %eax
	jmp .Lcreate_done
.Lcreate_release:
	xorl %edx, %edx
	movl $0x8000, %r8d
	callq VirtualFree
.Lcreate_failed:
	movl $11, %eax
	jmp .Lcreate_done
.Lcreate_invalid:
	movl $22, %eax
.Lcreate_done:
	addq $88, %rsp
	retq
.seh_endproc

.seh_proc windows_thread_entry
windows_thread_entry:
	subq $216, %rsp
	.seh_stackalloc 216
	movdqu %xmm6, 32(%rsp)
	.seh_savexmm xmm6, 32
	movdqu %xmm7, 48(%rsp)
	.seh_savexmm xmm7, 48
	movdqu %xmm8, 64(%rsp)
	.seh_savexmm xmm8, 64
	movdqu %xmm9, 80(%rsp)
	.seh_savexmm xmm9, 80
	movdqu %xmm10, 96(%rsp)
	.seh_savexmm xmm10, 96
	movdqu %xmm11, 112(%rsp)
	.seh_savexmm xmm11, 112
	movdqu %xmm12, 128(%rsp)
	.seh_savexmm xmm12, 128
	movdqu %xmm13, 144(%rsp)
	.seh_savexmm xmm13, 144
	movdqu %xmm14, 160(%rsp)
	.seh_savexmm xmm14, 160
	movdqu %xmm15, 176(%rsp)
	.seh_savexmm xmm15, 176
	movq %rdi, 192(%rsp)
	.seh_savereg rdi, 192
	movq %rsi, 200(%rsp)
	.seh_savereg rsi, 200
	.seh_endprologue

	# Windows enters with RCX. The Meh callback uses the internal SysV ABI.
	movq %rcx, 208(%rsp)
	movq 16(%rcx), %rdi
	callq *8(%rcx)
	movq 208(%rsp), %rcx
	movq %rax, 24(%rcx)
	movdqu 32(%rsp), %xmm6
	movdqu 48(%rsp), %xmm7
	movdqu 64(%rsp), %xmm8
	movdqu 80(%rsp), %xmm9
	movdqu 96(%rsp), %xmm10
	movdqu 112(%rsp), %xmm11
	movdqu 128(%rsp), %xmm12
	movdqu 144(%rsp), %xmm13
	movdqu 160(%rsp), %xmm14
	movdqu 176(%rsp), %xmm15
	movq 192(%rsp), %rdi
	movq 200(%rsp), %rsi
	xorl %eax, %eax
	addq $216, %rsp
	retq
.seh_endproc

.globl meh_native_thread_join
.seh_proc meh_native_thread_join
meh_native_thread_join:
	subq $56, %rsp
	.seh_stackalloc 56
	.seh_endprologue
	testq %rcx, %rcx
	jz .Ljoin_invalid
	movq %rcx, 32(%rsp)
	movq %rdx, 40(%rsp)
	movq (%rcx), %rcx
	movl $-1, %edx
	callq WaitForSingleObject
	testl %eax, %eax
	jnz .Ljoin_failed
	movq 32(%rsp), %rcx
	movq (%rcx), %rcx
	callq CloseHandle
	testl %eax, %eax
	jz .Ljoin_failed

	movq 32(%rsp), %rcx
	movq 40(%rsp), %rdx
	testq %rdx, %rdx
	jz .Ljoin_release
	movq 24(%rcx), %rax
	movq %rax, (%rdx)
.Ljoin_release:
	xorl %edx, %edx
	movl $0x8000, %r8d
	callq VirtualFree
	xorl %eax, %eax
	jmp .Ljoin_done
.Ljoin_failed:
	movl $9, %eax
	jmp .Ljoin_done
.Ljoin_invalid:
	movl $22, %eax
.Ljoin_done:
	addq $56, %rsp
	retq
.seh_endproc

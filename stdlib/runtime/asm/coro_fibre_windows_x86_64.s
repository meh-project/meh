.text
.globl meh_windows_current_fibre
meh_windows_current_fibre:
	# Follow the TEB self pointer before reading NT_TIB.FiberData.
	movq %gs:48, %rax
	movq 32(%rax), %rax
	retq

.globl meh_windows_fibre_entry_address
meh_windows_fibre_entry_address:
	leaq windows_fibre_entry(%rip), %rax
	retq

.seh_proc windows_fibre_entry
windows_fibre_entry:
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

	# Run the internal SysV callback with its machine-word argument.
	movq %rcx, 208(%rsp)
	movq 24(%rcx), %rdi
	callq *16(%rcx)
	movq 208(%rsp), %rcx
	movq %rax, 32(%rcx)
	movl $1, 40(%rcx)
	# Returning to Win32 would exit the thread. Return to the root fibre.
	movq 8(%rcx), %rax
	movq (%rax), %rcx
	callq SwitchToFiber
	ud2
.seh_endproc

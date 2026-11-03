// Signal-safe entry: no allocation, scheduler, TLS or libc calls.
// The raw syscall adapter preserves errno. State: fd@0, atomic drops@4.
.text
.private_extern _meh_signal_state
.private_extern _meh_signal_handler
.private_extern _meh_signal_enqueue
.p2align 4
.globl _meh_signal_state
_meh_signal_state:
	leaq Lsignal_state(%rip), %rax
	ret
.globl _meh_signal_handler
_meh_signal_handler:
	leaq _meh_signal_enqueue(%rip), %rax
	ret
.globl _meh_signal_enqueue
_meh_signal_enqueue:
	.cfi_startproc
	subq $40, %rsp
	.cfi_adjust_cfa_offset 40
	movb %dil, 8(%rsp)
	movl Lsignal_state(%rip), %esi
	testl %esi, %esi
	js 3f
	movl $4, %edi
	leaq 8(%rsp), %rdx
	movl $1, %ecx
	xorl %r8d, %r8d
	xorl %r9d, %r9d
	movq $0, (%rsp)
	call _meh_syscall6
	cmpq $-35, %rax
	jne 3f
	leaq Lsignal_state+4(%rip), %rsi
	movl (%rsi), %eax
1:
	cmpl $0x7fffffff, %eax
	jae 3f
	leal 1(%rax), %ecx
	lock cmpxchgl %ecx, (%rsi)
	jne 1b
3:
	addq $40, %rsp
	.cfi_adjust_cfa_offset -40
	ret
	.cfi_endproc
.data
.p2align 3
Lsignal_state:
	.long -1
	.long 0
.subsections_via_symbols

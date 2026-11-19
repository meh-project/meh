// Signal-safe entry: no allocation, scheduler, TLS or libc calls.
// The raw syscall adapter preserves errno. State: fd@0, atomic drops@4.
.text
.hidden meh_signal_state
.hidden meh_signal_handler
.hidden meh_signal_enqueue
.p2align 4
.globl meh_signal_state
meh_signal_state:
	leaq Lsignal_state(%rip), %rax
	ret
.globl meh_signal_handler
meh_signal_handler:
	leaq meh_signal_enqueue(%rip), %rax
	ret
.globl meh_signal_enqueue
meh_signal_enqueue:
	.cfi_startproc
	subq $40, %rsp
	.cfi_adjust_cfa_offset 40
	movb %dil, 8(%rsp)
	movl Lsignal_state(%rip), %esi
	testl %esi, %esi
	js 3f
	movl $1, %edi
	leaq 8(%rsp), %rdx
	movl $1, %ecx
	xorl %r8d, %r8d
	xorl %r9d, %r9d
	movq $0, (%rsp)
	call meh_syscall6
	cmpq $-11, %rax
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
.globl meh_signal_restorer_address
.hidden meh_signal_restorer_address
meh_signal_restorer_address:
	leaq meh_signal_restorer(%rip), %rax
	ret
.globl meh_signal_restorer
.hidden meh_signal_restorer
meh_signal_restorer:
	movq $15, %rax
	syscall
.data
.p2align 3
Lsignal_state:
	.long -1
	.long 0
.section .note.GNU-stack,"",@progbits

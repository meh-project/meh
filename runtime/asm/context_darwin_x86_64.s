.tbss _meh_tls_state$tlv$init, 32, 3
.section __DATA,__thread_vars,thread_local_variables
_meh_tls_state:
	.quad __tlv_bootstrap
	.quad 0
	.quad _meh_tls_state$tlv$init
.data
.p2align 3
_meh_tls_fast_state:
	.space 32
_meh_tls_multiworker_flag:
	.quad 0
.text
.subsections_via_symbols
.globl _meh_frame_base
_meh_frame_base:
	leaq 8(%rsp), %rax
	retq
.globl _exit
_exit:
	movl $0x2000001, %eax
	syscall
1:
	jmp 1b
.globl _strlen
_strlen:
	xorl %eax, %eax
1:
	cmpb $0, (%rdi,%rax)
	je 2f
	incq %rax
	jmp 1b
2:
	retq
.globl _bzero
_bzero:
	testq %rsi, %rsi
	je 4f
	xorl %eax, %eax
3:
	movb %al, (%rdi)
	incq %rdi
	decq %rsi
	jne 3b
4:
	retq
.globl _meh_tls_worker_get
_meh_tls_worker_get:
	cmpq $0, _meh_tls_multiworker_flag(%rip)
	jne 1f
	movq _meh_tls_fast_state(%rip), %rax
	retq
1:
	pushq %rbp
	movq %rsp, %rbp
	movq _meh_tls_state@TLVP(%rip), %rdi
	callq *(%rdi)
	movq (%rax), %rax
	popq %rbp
	retq
.globl _meh_tls_worker_set
_meh_tls_worker_set:
	cmpq $0, _meh_tls_multiworker_flag(%rip)
	jne 1f
	movq %rdi, _meh_tls_fast_state(%rip)
	retq
1:
	pushq %rdi
	movq _meh_tls_state@TLVP(%rip), %rdi
	callq *(%rdi)
	popq %rdi
	movq %rdi, (%rax)
	retq
.globl _meh_tls_coro_get
_meh_tls_coro_get:
	cmpq $0, _meh_tls_multiworker_flag(%rip)
	jne 1f
	movq _meh_tls_fast_state+8(%rip), %rax
	retq
1:
	pushq %rbp
	movq %rsp, %rbp
	movq _meh_tls_state@TLVP(%rip), %rdi
	callq *(%rdi)
	movq 8(%rax), %rax
	popq %rbp
	retq
.globl _meh_tls_coro_set
_meh_tls_coro_set:
	cmpq $0, _meh_tls_multiworker_flag(%rip)
	jne 1f
	movq %rdi, _meh_tls_fast_state+8(%rip)
	retq
1:
	pushq %rdi
	movq _meh_tls_state@TLVP(%rip), %rdi
	callq *(%rdi)
	popq %rdi
	movq %rdi, 8(%rax)
	retq
.globl _meh_tls_stack_limit_get
_meh_tls_stack_limit_get:
	movq %r15, %rax
	retq
.globl _meh_stack_limit
_meh_stack_limit:
	jmp _meh_tls_stack_limit_get
.globl _meh_tls_stack_limit_set
_meh_tls_stack_limit_set:
	movq %rdi, %r15
	retq
.globl _meh_tls_alt_stack_get
_meh_tls_alt_stack_get:
	cmpq $0, _meh_tls_multiworker_flag(%rip)
	jne 1f
	movq _meh_tls_fast_state+24(%rip), %rax
	retq
1:
	pushq %rbp
	movq %rsp, %rbp
	movq _meh_tls_state@TLVP(%rip), %rdi
	callq *(%rdi)
	movq 24(%rax), %rax
	popq %rbp
	retq
.globl _meh_tls_alt_stack_set
_meh_tls_alt_stack_set:
	cmpq $0, _meh_tls_multiworker_flag(%rip)
	jne 1f
	movq %rdi, _meh_tls_fast_state+24(%rip)
	retq
1:
	pushq %rdi
	movq _meh_tls_state@TLVP(%rip), %rdi
	callq *(%rdi)
	popq %rdi
	movq %rdi, 24(%rax)
	retq
.globl _meh_tls_multiworker_transition
_meh_tls_multiworker_transition:
	pushq %rbp
	movq %rsp, %rbp
	movq _meh_tls_state@TLVP(%rip), %rdi
	callq *(%rdi)
	movq _meh_tls_fast_state(%rip), %rcx
	movq %rcx, (%rax)
	movq _meh_tls_fast_state+8(%rip), %rcx
	movq %rcx, 8(%rax)
	movq _meh_tls_fast_state+16(%rip), %rcx
	movq %rcx, 16(%rax)
	movq _meh_tls_fast_state+24(%rip), %rcx
	movq %rcx, 24(%rax)
	movq $1, _meh_tls_multiworker_flag(%rip)
	popq %rbp
	retq

.globl _meh_stack_prepare
_meh_stack_prepare:
	pushq %rbp
	movq %rsp, %rbp
	subq $256, %rsp
	callq _meh_tls_alt_stack_get
	testq %rax, %rax
	jne 9f
	movq $262144, %rdi
	callq _mehfn.coroMemReserve
	testq %rax, %rax
	je 8f
	movq %rax, -16(%rbp)
	movq %rax, %rdi
	movq $262144, %rsi
	movq $3, %rdx
	callq _mehfn.coroMemCommit
	testq %rax, %rax
	jne 8f
	movq -16(%rbp), %rax
	movq %rax, -64(%rbp)
	movq $262144, -56(%rbp)
	movq $0, -48(%rbp)
	leaq -64(%rbp), %rdi
	xorl %esi, %esi
	movl $0x2000035, %eax
	syscall
	movq -16(%rbp), %rdi
	callq _meh_tls_alt_stack_set
	leaq -240(%rbp), %rdi
	xorl %eax, %eax
	movl $2, %ecx
	rep stosq
	leaq _meh_stack_growth_handler(%rip), %rax
	movq %rax, -240(%rbp)
	movl $0x41, -228(%rbp)
	movl $11, %edi
	leaq -240(%rbp), %rsi
	xorl %edx, %edx
	// libc supplies the kernel-only signal trampoline for this public layout.
	callq _sigaction
	movl $10, %edi
	leaq -240(%rbp), %rsi
	xorl %edx, %edx
	callq _sigaction
	jmp 9f
8:
	callq _mehfn.meh_oom
9:
	addq $256, %rsp
	popq %rbp
	retq

.globl _meh_stack_growth_handler
_meh_stack_growth_handler:
	pushq %rbp
	movq %rsp, %rbp
	subq $32, %rsp
	movl %edi, -4(%rbp)
	movq 24(%rsi), %rdi
	movq %rdx, %rsi
	callq _mehfn.coroStackGrowthSignal
	testl %eax, %eax
	jnz 1f
	movl -4(%rbp), %edi
	xorl %eax, %eax
	movq %rax, -32(%rbp)
	movq %rax, -24(%rbp)
	leaq -32(%rbp), %rsi
	xorl %edx, %edx
	callq _sigaction
	// Re-deliver through the BSD kill syscall rather than libc raise.
	movl $20, %eax
	orl $0x2000000, %eax
	syscall
	movq %rax, %rdi
	movl -4(%rbp), %esi
	movl $37, %eax
	orl $0x2000000, %eax
	syscall
1:
	addq $32, %rsp
	popq %rbp
	retq

.text
.globl _meh_process_peak_rss
_meh_process_peak_rss:
	subq $168, %rsp
	movq $0, 8(%rsp)
	movl $117, %edi
	xorl %esi, %esi
	leaq 16(%rsp), %rdx
	xorl %ecx, %ecx
	xorl %r8d, %r8d
	xorl %r9d, %r9d
	callq _meh_syscall6
	testq %rax, %rax
	jne 1f
	movq 48(%rsp), %rax
	jmp 2f
1:
	xorl %eax, %eax
2:
	addq $168, %rsp
	retq
.globl _meh_native_cond_signal
_meh_native_cond_signal:
	lock incl (%rdi)
	movl $4, %esi
	xorl %edx, %edx
	jmp _os_sync_wake_by_address_any
.globl _meh_native_cond_broadcast
_meh_native_cond_broadcast:
	lock incl (%rdi)
	movl $4, %esi
	xorl %edx, %edx
	jmp _os_sync_wake_by_address_all
.globl _meh_native_cond_wait
_meh_native_cond_wait:
	subq $40, %rsp
	movq %rdi, 0(%rsp)
	movq %rsi, 8(%rsp)
	movl (%rdi), %eax
	movl %eax, 16(%rsp)
	movq %rsi, %rdi
	callq _meh_native_mutex_unlock
1:
	movq 0(%rsp), %rdi
	movl 16(%rsp), %esi
	movl $4, %edx
	xorl %ecx, %ecx
	callq _os_sync_wait_on_address
	testl %eax, %eax
	je 2f
	movq 0(%rsp), %rdi
	movl (%rdi), %eax
	cmpl 16(%rsp), %eax
	je 2f
2:
	movq 8(%rsp), %rdi
	callq _meh_native_mutex_lock
	addq $40, %rsp
	retq
.globl _meh_native_mutex_lock
_meh_native_mutex_lock:
	jmp _os_unfair_lock_lock
.globl _meh_native_mutex_unlock
_meh_native_mutex_unlock:
	jmp _os_unfair_lock_unlock
.globl _meh_stage2_cond_signal
_meh_stage2_cond_signal:
	lock incl (%rdi)
	movq %rdi, %rdx
	movl $516, %edi
	movl $1, %esi
	xorl %ecx, %ecx
	xorl %r8d, %r8d
	xorl %r9d, %r9d
	jmp _meh_syscall6
.globl _meh_stage2_cond_broadcast
_meh_stage2_cond_broadcast:
	lock incl (%rdi)
	movq %rdi, %rdx
	movl $516, %edi
	movl $0x101, %esi
	xorl %ecx, %ecx
	xorl %r8d, %r8d
	xorl %r9d, %r9d
	jmp _meh_syscall6
.globl _meh_stage2_cond_wait
_meh_stage2_cond_wait:
	subq $40, %rsp
	movq %rdi, 0(%rsp)
	movq %rsi, 8(%rsp)
	movl (%rdi), %eax
	movl %eax, 16(%rsp)
	movq %rsi, %rdi
	callq _meh_stage2_mutex_unlock
1:
	movq 0(%rsp), %rdi
	movl 16(%rsp), %esi
	movq %rdi, %rdx
	movq %rsi, %rcx
	movl $515, %edi
	movl $1, %esi
	xorl %r8d, %r8d
	xorl %r9d, %r9d
	callq _meh_syscall6
	testl %eax, %eax
	je 2f
	movq 0(%rsp), %rdi
	movl (%rdi), %eax
	cmpl 16(%rsp), %eax
	je 2f
2:
	movq 8(%rsp), %rdi
	callq _meh_stage2_mutex_lock
	addq $40, %rsp
	retq
.globl _meh_stage2_mutex_lock
_meh_stage2_mutex_lock:
	movl $1, %ecx
1:
	// A failed cmpxchg loads the held value into EAX.
	xorl %eax, %eax
	lock cmpxchgl %ecx, (%rdi)
	je 2f
	pause
	jmp 1b
2:
	retq
.globl _meh_stage2_mutex_unlock
_meh_stage2_mutex_unlock:
	movl $0, (%rdi)
	retq
.globl _meh_native_thread_create
_meh_native_thread_create:
	subq $8, %rsp
	callq _pthread_create
	addq $8, %rsp
	retq
.globl _meh_native_thread_join
_meh_native_thread_join:
	subq $8, %rsp
	callq _pthread_join
	addq $8, %rsp
	retq
.globl _meh_native_thread_id
_meh_native_thread_id:
	// The TLS block is unique per OS thread and avoids the pthread_self ABI.
	movq _meh_tls_state@TLVP(%rip), %rdi
	callq *(%rdi)
	movq %rax, %rdi
	movq %rdi, %rax
	retq
.globl _meh_native_page_size
_meh_native_page_size:
	movl $4096, %eax
	retq
.globl _meh_native_processor_count
_meh_native_processor_count:
	// sysctl CTL_HW/HW_NCPU replaces the libc sysconf wrapper.
	subq $32, %rsp
	movl $6, 0(%rsp)
	movl $3, 4(%rsp)
	movq $4, 8(%rsp)
	leaq 16(%rsp), %rdx
	leaq 8(%rsp), %r10
	movq %rsp, %rdi
	movl $2, %esi
	xorl %r8d, %r8d
	xorl %r9d, %r9d
	movl $202, %eax
	orl $0x2000000, %eax
	syscall
	jc 1f
	movl 16(%rsp), %eax
	addq $32, %rsp
	retq
1:
	movl $1, %eax
	addq $32, %rsp
	retq
.globl _meh_relocate_address
_meh_relocate_address:
	addq %rsi, %rdi
	movq %rdi, %rax
	retq
// ucontext_t points to mcontext64 with a 16-byte exception state before
// the saved x86_thread_state64 registers.
.globl _meh_uc_pc
_meh_uc_pc:
	movq 48(%rdi), %rax
	movq 144(%rax), %rax
	retq
.globl _meh_uc_sp
_meh_uc_sp:
	movq 48(%rdi), %rax
	movq 72(%rax), %rax
	retq
.globl _meh_uc_fp
_meh_uc_fp:
	movq 48(%rdi), %rax
	movq 64(%rax), %rax
	retq
.globl _meh_uc_set_sp
_meh_uc_set_sp:
	movq 48(%rdi), %rax
	movq %rsi, 72(%rax)
	retq
.globl _meh_uc_set_fp
_meh_uc_set_fp:
	movq 48(%rdi), %rax
	movq %rsi, 64(%rax)
	retq
.globl _meh_uc_set_stack_limit
_meh_uc_set_stack_limit:
	movq 48(%rdi), %rax
	movq %rsi, 136(%rax)
	retq
.globl _meh_arena_assign
_meh_arena_assign:
	movq %rsi, 104(%rdi)
	movq %rsi, 64(%rdi)
	movq %rdx, 96(%rdi)
	movq %rdx, 72(%rdi)
	movq $0, 80(%rdi)
	movq $0, 112(%rdi)
	movl $1, 88(%rdi)
	retq
.globl _meh_arena_clear
_meh_arena_clear:
	movq $0, 104(%rdi)
	movq $0, 64(%rdi)
	movq $0, 96(%rdi)
	movq $0, 112(%rdi)
	movl $0, 88(%rdi)
	retq
.globl _meh_monotonic_ns
_meh_monotonic_ns:
	// XNU's commpage exports the calibrated TSC-to-nanoseconds transform.
	// Retry when the kernel updates the transform during a sleep/wake event.
	movq $0x7fffffe00000, %rsi
1:
	movl 0x68(%rsi), %r8d
	testl %r8d, %r8d
	jz 1b
	lfence
	rdtsc
	lfence
	shlq $32, %rdx
	orq %rdx, %rax
	movl 0x5c(%rsi), %ecx
	andl $0x1f, %ecx
	subq 0x50(%rsi), %rax
	shlq %cl, %rax
	movl 0x58(%rsi), %ecx
	mulq %rcx
	shrdq $32, %rdx, %rax
	addq 0x60(%rsi), %rax
	cmpl 0x68(%rsi), %r8d
	jne 1b
	retq
.globl _meh_stack_commit_growth
_meh_stack_commit_growth:
	movl $3, %edx
	jmp _meh_mprotect
.globl _meh_stack_grow_more
_meh_stack_grow_more:
	pushq %rbp
	movq %rsp, %rbp
	pushq %rbx
	pushq %r12
	pushq %r13
	pushq %r14
	pushq %r15
	subq $16, %rsp
	movq %rdi, %r12
	movq %rsi, %r13
	movq %rdx, %r14
	movq 64(%r12), %r15
	movq 80(%r12), %rax
	movq %rax, 0(%rsp)
	movq %rax, 8(%rsp)
1:
	movq 8(%rsp), %rax
	cmpq %r13, %rax
	jbe 4f
	movq 0(%rsp), %rbx
	subq %rax, %rbx
	cmpq %r14, %rbx
	jae 4f
	movq %rax, %rbx
	cmpq %r14, %rax
	jbe 2f
	subq %r14, %rbx
2:
	cmpq %r15, %rbx
	jb 4f
	movq %rbx, %rdi
	movq %rax, %rsi
	subq %rbx, %rsi
	movl $3, %edx
	callq _meh_mprotect
	testl %eax, %eax
	jne 4f
	movq %rbx, 8(%rsp)
	jmp 1b
4:
	movq 8(%rsp), %rax
	movq %rax, 80(%r12)
	addq $16, %rsp
	popq %r15
	popq %r14
	popq %r13
	popq %r12
	popq %rbx
	popq %rbp
	retq

# Darwin mprotect is syscall 74. Keep the stack-growth path independent of
# the libc wrapper while preserving its three-argument ABI.
.globl _meh_mprotect
_meh_mprotect:
	movq %rdx, %rcx
	movq %rsi, %rdx
	movq %rdi, %rsi
	movq $74, %rdi
	xorl %r8d, %r8d
	xorl %r9d, %r9d
	pushq $0
	callq _meh_syscall6
	addq $8, %rsp
	retq
.globl _meh_memmove_bytes
_meh_memmove_bytes:
	testq %rdx, %rdx
	je 3f
	cmpq %rsi, %rdi
	jb 1f
	leaq (%rsi,%rdx), %rax
	cmpq %rax, %rdi
	jae 1f
	leaq (%rdi,%rdx), %rdi
	leaq (%rsi,%rdx), %rsi
2:
	decq %rdx
	js 3f
	movb -1(%rsi), %al
	movb %al, -1(%rdi)
	decq %rsi
	decq %rdi
	jmp 2b
1:
	movb (%rsi), %al
	movb %al, (%rdi)
	incq %rsi
	incq %rdi
	decq %rdx
	jne 1b
3:
	retq
.globl _meh_memzero_bytes
_meh_memzero_bytes:
	testq %rsi, %rsi
	je 2f
1:
	movb $0, (%rdi)
	incq %rdi
	decq %rsi
	jne 1b
2:
	retq
.globl _meh_relocate_frame_chain
_meh_relocate_frame_chain:
	# Walk the copied frame chain on the new stack. The saved frame pointers
	# are still old addresses, so they are validated against the old copied
	# range [copyLo, oldTop) (rdi, rdx) and then shifted by delta. rcx is the
	# top of the new stack.
	testq %r8, %r8
	js 4f
	addq %r8, %rsi
	jmp 5f
4:
	movq %r8, %r10
	negq %r10
	subq %r10, %rsi
5:
	cmpq %rdi, %rsi
	 jb 8f
	leaq 8(%rsi), %r10
	cmpq %rcx, %r10
	 ja 8f
	movq (%rsi), %r11
	cmpq %rdi, %r11
	 jb 8f
	cmpq %rdx, %r11
	jae 8f
	addq %r8, %r11
	movq %r11, (%rsi)
	movq %r11, %rsi
	jmp 5b
8:
	retq
.globl _meh_relocate_context
_meh_relocate_context:
	xorq %r8, %r8
1:
	cmpq $48, %r8
	jae 3f
	# Saved general registers may contain private scalars, not just pointers.
	movq (%rdi,%r8), %r9
	movq %r9, %r10
	addq %rcx, %r10
	cmpq %rsi, %r9
	cmovbq %r9, %r10
	cmpq %rdx, %r9
	cmovaeq %r9, %r10
	movq %r10, (%rdi,%r8)
	addq $8, %r8
	jmp 1b
3:
	movq 48(%rdi), %r9
	cmpq %rsi, %r9
	jb 6f
	cmpq %rdx, %r9
	jae 6f
	testq %rcx, %rcx
	js 7f
	addq %rcx, %r9
	jmp 8f
7:
	movq %rcx, %r10
	negq %r10
	subq %r10, %r9
8:
	movq %r9, 48(%rdi)
6:
	retq
.globl _meh_ctx_switch
_meh_ctx_switch:
	movq %rbx, 0(%rdi)
	movq %rbp, 8(%rdi)
	movq %r12, 16(%rdi)
	movq %r13, 24(%rdi)
	movq %r14, 32(%rdi)
	movq %r15, 40(%rdi)
	leaq 8(%rsp), %rax
	movq %rax, 48(%rdi)
	movq (%rsp), %rax
	movq %rax, 56(%rdi)
	movq 0(%rsi), %rbx
	movq 8(%rsi), %rbp
	movq 16(%rsi), %r12
	movq 24(%rsi), %r13
	movq 32(%rsi), %r14
	movq 40(%rsi), %r15
	movq 48(%rsi), %rsp
	movq 56(%rsi), %rax
	jmp *%rax
.globl _meh_ctx_restore
_meh_ctx_restore:
	movq 0(%rdi), %rbx
	movq 8(%rdi), %rbp
	movq 16(%rdi), %r12
	movq 24(%rdi), %r13
	movq 32(%rdi), %r14
	movq 40(%rdi), %r15
	movq 48(%rdi), %rsp
	movq 56(%rdi), %rax
	jmp *%rax
.globl _meh_ctx_prepare
_meh_ctx_prepare:
	movq %rsi, 0(%rdi)
	subq $8, %rdx
	movq %rdx, 48(%rdi)
	movq %rcx, 56(%rdi)
	movq %r8, 40(%rdi)
	retq
.globl _meh_coro_context_sp
_meh_coro_context_sp:
	movq 48(%rdi), %rax
	retq
.globl _meh_current_sp
_meh_current_sp:
	movq %rsp, %rax
	retq
.globl _meh_current_fp
_meh_current_fp:
	movq %rbp, %rax
	retq
.globl _meh_coro_bootstrap
_meh_coro_bootstrap:
	movq %rbx, %rdi
	jmp _mehfn.coroStart
.globl _meh_coro_bootstrap_address
_meh_coro_bootstrap_address:
	leaq _meh_coro_bootstrap(%rip), %rax
	retq
.globl _meh_coro_worker_thread_address
_meh_coro_worker_thread_address:
	leaq _meh_coro_worker_thread_trampoline(%rip), %rax
	retq
.globl _meh_coro_worker_thread_trampoline
_meh_coro_worker_thread_trampoline:
	xorq %r15, %r15
	jmp _mehfn.coroNativeWorkerThread
.globl _meh_runtime_entry_adapter
_meh_runtime_entry_adapter:
	jmpq *%rdi
.globl _meh_runtime_main
_meh_runtime_main:
	xorq %r15, %r15
	pushq %r12
	movq %rdi, %r12
	callq _mehfn.runtimeStartup
	movq %r12, %rdi
	leaq _meh_runtime_entry_adapter(%rip), %rsi
	callq _mehfn.coroRuntimeMain
	popq %r12
	retq
.globl _meh_runtime_main_simple
_meh_runtime_main_simple:
	xorq %r15, %r15
	pushq %r12
	movq %rdi, %r12
	callq _mehfn.runtimeStartup
	callq *%r12
	popq %r12
	retq
.globl _meh_morestack
_meh_morestack:
	// The migration entry is the low end of the copied image. Keep every
	// register restored after migration at or above that boundary.
	push %rbp
	mov %rsp, %rbp
	sub $80, %rsp
	mov %rdi, -64(%rbp)
	mov %rsi, -56(%rbp)
	mov %rdx, -48(%rbp)
	mov %rcx, -40(%rbp)
	mov %r8, -32(%rbp)
	mov %r9, -24(%rbp)
	mov %rbx, -16(%rbp)
	mov 0(%rbp), %rbx
	mov %rbx, -80(%rbp)
	mov 8(%rbp), %rbx
	mov %rbx, -72(%rbp)
	mov %r15, -8(%rbp)
	xor %r15, %r15
	// Keep the migration frame on the old stack, but run the policy-side
	// migration on the per-thread emergency stack when the old arena slot is
	// nearly exhausted.
	call _meh_tls_alt_stack_get
	testq %rax, %rax
	je 1f
	addq $262144, %rax
	andq $-16, %rax
	movq %rax, %rsp
1:
	mov -64(%rbp), %rdi
	lea -80(%rbp), %rsi
	mov -8(%rbp), %rdx
	call _mehfn.coroMorestack
	mov 8(%rax), %r11
	mov 0(%rax), %rbp
	lea 96(%rax), %rsp
	mov 16(%rax), %rdi
	mov 24(%rax), %rsi
	mov 32(%rax), %rdx
	mov 40(%rax), %rcx
	mov 48(%rax), %r8
	mov 56(%rax), %r9
	mov 64(%rax), %rbx
	jmp *%r11

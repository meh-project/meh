.section .tbss,"awT",@nobits
.p2align 3
meh_tls_state:
	.zero 32

.text
.globl meh_frame_base
.type meh_frame_base,@function
meh_frame_base:
	leaq 8(%rsp), %rax
	retq
.size meh_frame_base, .-meh_frame_base
.globl meh_tls_multiworker_transition
.type meh_tls_multiworker_transition,@function
meh_tls_multiworker_transition:
	retq
.size meh_tls_multiworker_transition, .-meh_tls_multiworker_transition
# Keep fallbacks for minimal links while allowing a static libc definition.
.weak strlen
strlen:
	xorl %eax, %eax
1:
	cmpb $0, (%rdi,%rax)
	je 2f
	incq %rax
	jmp 1b
2:
	retq
.weak bzero
bzero:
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
.globl meh_tls_worker_get
.type meh_tls_worker_get,@function
meh_tls_worker_get:
	movq meh_tls_state@GOTTPOFF(%rip), %r10
	movq %fs:(%r10), %rax
	retq
.size meh_tls_worker_get, .-meh_tls_worker_get
.globl meh_tls_worker_set
.type meh_tls_worker_set,@function
meh_tls_worker_set:
	movq meh_tls_state@GOTTPOFF(%rip), %r10
	movq %rdi, %fs:(%r10)
	retq
.size meh_tls_worker_set, .-meh_tls_worker_set
.globl meh_tls_coro_get
.type meh_tls_coro_get,@function
meh_tls_coro_get:
	movq meh_tls_state@GOTTPOFF(%rip), %r10
	movq %fs:8(%r10), %rax
	retq
.size meh_tls_coro_get, .-meh_tls_coro_get
.globl meh_tls_coro_set
.type meh_tls_coro_set,@function
meh_tls_coro_set:
	movq meh_tls_state@GOTTPOFF(%rip), %r10
	movq %rdi, %fs:8(%r10)
	retq
.size meh_tls_coro_set, .-meh_tls_coro_set
.globl meh_tls_stack_limit_get
.type meh_tls_stack_limit_get,@function
meh_tls_stack_limit_get:
	movq meh_tls_state@GOTTPOFF(%rip), %r10
	movq %fs:16(%r10), %rax
	retq
.size meh_tls_stack_limit_get, .-meh_tls_stack_limit_get
.globl meh_stack_limit
.type meh_stack_limit,@function
meh_stack_limit:
	jmp meh_tls_stack_limit_get
.size meh_stack_limit, .-meh_stack_limit
.globl meh_tls_stack_limit_set
.type meh_tls_stack_limit_set,@function
meh_tls_stack_limit_set:
	movq meh_tls_state@GOTTPOFF(%rip), %r10
	movq %rdi, %fs:16(%r10)
	retq
.size meh_tls_stack_limit_set, .-meh_tls_stack_limit_set
.globl meh_tls_alt_stack_get
.type meh_tls_alt_stack_get,@function
meh_tls_alt_stack_get:
	movq meh_tls_state@GOTTPOFF(%rip), %r10
	movq %fs:24(%r10), %rax
	retq
.size meh_tls_alt_stack_get, .-meh_tls_alt_stack_get
.globl meh_tls_alt_stack_set
.type meh_tls_alt_stack_set,@function
meh_tls_alt_stack_set:
	movq meh_tls_state@GOTTPOFF(%rip), %r10
	movq %rdi, %fs:24(%r10)
	retq
.size meh_tls_alt_stack_set, .-meh_tls_alt_stack_set

.globl meh_stack_prepare
meh_stack_prepare:
	pushq %rbp
	movq %rsp, %rbp
	subq $256, %rsp
	callq meh_tls_alt_stack_get
	testq %rax, %rax
	jne 9f
	movq $262144, %rdi
	callq mehfn.coroMemReserve
	testq %rax, %rax
	je 8f
	movq %rax, -16(%rbp)
	movq %rax, %rdi
	movq $262144, %rsi
	movq $3, %rdx
	callq mehfn.coroMemCommit
	testq %rax, %rax
	jne 8f
	movq -16(%rbp), %rax
	movq %rax, -64(%rbp)
	movq $0, -56(%rbp)
	movq $262144, -48(%rbp)
	leaq -64(%rbp), %rdi
	xorl %esi, %esi
	movl $131, %eax
	syscall
	movq -16(%rbp), %rdi
	callq meh_tls_alt_stack_set
	leaq -240(%rbp), %rdi
	xorl %eax, %eax
	movq $19, %rcx
	rep stosq
	movq meh_stack_growth_handler@GOTPCREL(%rip), %rax
	movq %rax, -240(%rbp)
	// Linux rt_sigaction uses handler, flags, restorer and a compact
	// kernel sigset.  Do not pass the larger libc sigaction layout.
	movl $0x0c000004, -232(%rbp)
	leaq meh_signal_restorer(%rip), %rax
	movq %rax, -224(%rbp)
	movl $11, %edi
	leaq -240(%rbp), %rsi
	xorl %edx, %edx
	movl $13, %eax
	movl $8, %r10d
	syscall
	movl $10, %edi
	leaq -240(%rbp), %rsi
	xorl %edx, %edx
	movl $13, %eax
	movl $8, %r10d
	syscall
	jmp 9f
8:
	callq mehfn.meh_oom
9:
	addq $256, %rsp
	popq %rbp
	retq

.globl meh_stack_growth_handler
meh_stack_growth_handler:
	pushq %rbp
	movq %rsp, %rbp
	// Keep the saved signal outside the complete kernel sigaction record.
	subq $48, %rsp
	movl %edi, -4(%rbp)
	movq 16(%rsi), %rdi
	movq %rdx, %rsi
	callq mehfn.coroStackGrowthSignal
	testb %al, %al
	jnz 1f
	// Restore the default action and re-deliver the signal without libc.
	leaq -40(%rbp), %rdi
	xorl %eax, %eax
	movq $4, %rcx
	rep stosq
	movl -4(%rbp), %edi
	leaq -40(%rbp), %rsi
	xorl %edx, %edx
	movl $13, %eax
	movl $8, %r10d
	syscall
	movl $39, %eax
	syscall
	movl -4(%rbp), %esi
	movl %eax, %edi
	movl $62, %eax
	syscall
1:
	addq $48, %rsp
	popq %rbp
	retq

.p2align 4
meh_signal_restorer:
	movl $15, %eax
	syscall

.globl meh_process_peak_rss
meh_process_peak_rss:
	subq $168, %rsp
	xorl %edi, %edi
	leaq 16(%rsp), %rsi
	movl $98, %eax
	syscall
	testl %eax, %eax
	jne 1f
	movq 48(%rsp), %rax
	shlq $10, %rax
	jmp 2f
1:
	xorl %eax, %eax
2:
	addq $168, %rsp
	retq
.globl meh_native_mutex_lock
meh_native_mutex_lock:
1:
	// syscall destroys RCX, so restore the locked value on every retry.
	movl $1, %ecx
	xorl %eax, %eax
	lock cmpxchgl %ecx, (%rdi)
	je 2f
	movl $202, %eax
	movl $128, %esi
	movl $1, %edx
	xorl %r10d, %r10d
	xorl %r8d, %r8d
	xorl %r9d, %r9d
	syscall
	jmp 1b
2:
	retq
.globl meh_native_mutex_unlock
meh_native_mutex_unlock:
	movl $0, %eax
	xchgl %eax, (%rdi)
	cmpl $1, %eax
	jne 1f
	movl $202, %eax
	movl $129, %esi
	movl $1, %edx
	movl $1, %r10d
	xorl %r8d, %r8d
	xorl %r9d, %r9d
	syscall
1:
	retq
.globl meh_native_thread_create
.globl meh_native_thread_create_host
meh_native_thread_create:
meh_native_thread_create_host:
	movq pthread_create@GOTPCREL(%rip), %r11
	jmp .Lmeh_native_host_call
.globl meh_native_dladdr_host
meh_native_dladdr_host:
	movq dladdr@GOTPCREL(%rip), %r11
	jmp .Lmeh_native_host_call
.globl meh_native_flock_host
meh_native_flock_host:
	movq flock@GOTPCREL(%rip), %r11
	jmp .Lmeh_native_host_call
.globl meh_native_math_host
meh_native_math_host:
	movq %rdi, %r11
	jmp .Lmeh_native_host_call
.globl meh_native_thread_join
.globl meh_native_thread_join_host
meh_native_thread_join:
meh_native_thread_join_host:
	movq pthread_join@GOTPCREL(%rip), %r11
.Lmeh_native_host_call:
	// libc has no Meh frame budget and cannot participate in copied-stack
	// growth. Borrow the suspended scheduler stack while the caller's image
	// stays stationary. pthread starts callbacks only on the new OS thread;
	// dladdr examines loader metadata and flock locks a descriptor without
	// re-entering Meh. flock keeps libc's errno and signed int result intact.
	// Preserve the public ABI, including all callee-saved registers and the
	// signed int -> int64 result. These host aliases reject older providers
	// at link time when selected by the native compiler.
	pushq %rbx
	pushq %r12
	pushq %r13
	movq %rsp, %rbx
	movq %r11, %r13
	movq meh_tls_state@GOTTPOFF(%rip), %r10
	movq %fs:16(%r10), %r12
	testq %r12, %r12
	je 2f
	movq %fs:8(%r10), %rax
	testq %rax, %rax
	je 3f
	movq 8(%rax), %rax
	testq %rax, %rax
	je 3f
	movq 48(%rax), %rax
	testq %rax, %rax
	je 3f
	// Leave the scheduler's entire SysV red zone intact and align before
	// CALL. The context image itself is read-only throughout the borrow.
	subq $128, %rax
	andq $-16, %rax
	movq %rax, %rsp
	movq $0, %fs:16(%r10)
2:
	callq *%r13
	movslq %eax, %rax
	movq %rbx, %rsp
	movq meh_tls_state@GOTTPOFF(%rip), %r10
	movq %r12, %fs:16(%r10)
	popq %r13
	popq %r12
	popq %rbx
	retq
3:
	ud2
.globl meh_native_foreign_host
.type meh_native_foreign_host,@function
meh_native_foreign_host:
	// r11 is the C target and r10 is the size of its stack arguments.
	// The call is synchronous and borrows the suspended scheduler stack.
	movq meh_tls_state@GOTTPOFF(%rip), %rax
	cmpq $0, %fs:16(%rax)
	je .Lforeign_direct
	pushq %rbx
	pushq %r12
	pushq %r13
	pushq %r14
	pushq %r15
	movq %rsp, %rbx
	movq %fs:16(%rax), %r12
	movq %r11, %r13
	movq %fs:8(%rax), %r14
	testq %r14, %r14
	je .Lforeign_invalid
	movq 8(%r14), %r15
	testq %r15, %r15
	je .Lforeign_invalid
	movq 48(%r15), %r15
	testq %r15, %r15
	je .Lforeign_invalid
	movq $0, %fs:8(%rax)
	movq $0, %fs:16(%rax)
	leaq -128(%r15), %rsp
	subq %r10, %rsp
	andq $-16, %rsp
	// Keep the SysV register arguments intact while copying stack words.
	xorl %eax, %eax
.Lforeign_copy:
	cmpq %r10, %rax
	jae .Lforeign_call
	movq 48(%rbx,%rax), %r11
	movq %r11, (%rsp,%rax)
	addq $8, %rax
	jmp .Lforeign_copy
.Lforeign_call:
	callq *%r13
	movq %rbx, %rsp
	movq meh_tls_state@GOTTPOFF(%rip), %r10
	movq %r14, %fs:8(%r10)
	movq %r12, %fs:16(%r10)
	popq %r15
	popq %r14
	popq %r13
	popq %r12
	popq %rbx
	retq
.Lforeign_direct:
	jmp *%r11
.Lforeign_invalid:
	ud2
.size meh_native_foreign_host, .-meh_native_foreign_host
.globl meh_native_cond_signal
meh_native_cond_signal:
	lock incl (%rdi)
	movl $202, %eax
	movl $129, %esi
	movl $1, %edx
	movl $1, %r10d
	xorl %r8d, %r8d
	xorl %r9d, %r9d
	syscall
	retq
.globl meh_native_cond_broadcast
meh_native_cond_broadcast:
	lock incl (%rdi)
	movl $202, %eax
	movl $129, %esi
	movl $2147483647, %edx
	movl $1, %r10d
	xorl %r8d, %r8d
	xorl %r9d, %r9d
	syscall
	retq
.globl meh_native_cond_wait
meh_native_cond_wait:
	subq $24, %rsp
	movq %rdi, 0(%rsp)
	movq %rsi, 8(%rsp)
	movl (%rdi), %eax
	movl %eax, 16(%rsp)
	movq 8(%rsp), %rdi
	callq meh_native_mutex_unlock
1:
	movq 0(%rsp), %rdi
	movl 16(%rsp), %edx
	movl $202, %eax
	movl $128, %esi
	xorl %r10d, %r10d
	xorl %r8d, %r8d
	xorl %r9d, %r9d
	syscall
	movq 0(%rsp), %rdi
	movl (%rdi), %eax
	cmpl 16(%rsp), %eax
	je 1b
	movq 8(%rsp), %rdi
	callq meh_native_mutex_lock
	addq $24, %rsp
	retq
.globl meh_native_thread_id
meh_native_thread_id:
	movl $186, %eax
	syscall
	retq
.globl meh_native_page_size
meh_native_page_size:
	movl $4096, %eax
	retq
.globl meh_native_processor_count
meh_native_processor_count:
	// sched_getaffinity(0, sizeof(cpu_set_t), mask) reports the CPUs
	// available to this process.  The old sysconf wrapper crossed libc for
	// this simple query; keep the fallback conservative if the mask cannot
	// be read.
	subq $136, %rsp
	xorl %edi, %edi
	movl $128, %esi
	leaq 8(%rsp), %rdx
	movl $204, %eax
	syscall
	testq %rax, %rax
	jle 3f
	movl %eax, %ecx
	leaq 8(%rsp), %r8
	xorl %eax, %eax
	1:
	movq (%r8), %r9
	addq $8, %r8
	2:
	testq %r9, %r9
	je 4f
	incq %rax
	leaq -1(%r9), %r10
	andq %r10, %r9
	jmp 2b
	4:
	subl $8, %ecx
	jg 1b
	testq %rax, %rax
	jne 5f
	movl $1, %eax
	5:
	addq $136, %rsp
	retq
	3:
	movl $1, %eax
	addq $136, %rsp
	retq
.globl meh_relocate_address
meh_relocate_address:
	addq %rsi, %rdi
	movq %rdi, %rax
	retq
.globl meh_uc_pc
meh_uc_pc:
	// Linux embeds mcontext_t in ucontext_t; these are absolute field offsets.
	movq 168(%rdi), %rax
	retq
.globl meh_uc_sp
meh_uc_sp:
	movq 160(%rdi), %rax
	retq
.globl meh_uc_fp
meh_uc_fp:
	movq 120(%rdi), %rax
	retq
.globl meh_uc_set_sp
meh_uc_set_sp:
	movq %rsi, 160(%rdi)
	retq
.globl meh_uc_set_fp
meh_uc_set_fp:
	movq %rsi, 120(%rdi)
	retq
.globl meh_uc_set_stack_limit
meh_uc_set_stack_limit:
	movq meh_tls_state@GOTTPOFF(%rip), %r10
	movq %rsi, %fs:16(%r10)
	retq
.globl meh_arena_assign
meh_arena_assign:
	movq %rsi, 112(%rdi)
	movq %rsi, 72(%rdi)
	movq %rdx, 104(%rdi)
	movq %rdx, 80(%rdi)
	movq $0, 88(%rdi)
	movq $0, 120(%rdi)
	movl $1, 96(%rdi)
	retq
.globl meh_arena_clear
meh_arena_clear:
	movq $0, 112(%rdi)
	movq $0, 72(%rdi)
	movq $0, 104(%rdi)
	movq $0, 120(%rdi)
	movl $0, 96(%rdi)
	retq
.globl meh_monotonic_ns
meh_monotonic_ns:
	subq $24, %rsp
	movl $1, %edi
	movq %rsp, %rsi
	movl $228, %eax
	syscall
	testq %rax, %rax
	jne 1f
	movq 0(%rsp), %rax
	imulq $1000000000, %rax
	addq 8(%rsp), %rax
	addq $24, %rsp
	retq
1:
	xorl %eax, %eax
	addq $24, %rsp
	retq
.globl meh_stack_commit_growth
meh_stack_commit_growth:
	movl $3, %edx
	movl $10, %eax
	syscall
	retq
.globl meh_stack_grow_more
meh_stack_grow_more:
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
	movq 72(%r12), %r15
	movq 88(%r12), %rax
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
	callq meh_stack_commit_growth
	testl %eax, %eax
	jne 4f
	movq %rbx, 8(%rsp)
	jmp 1b
4:
	movq 8(%rsp), %rax
	movq %rax, 88(%r12)
	addq $16, %rsp
	popq %r15
	popq %r14
	popq %r13
	popq %r12
	popq %rbx
	popq %rbp
	retq
.globl meh_memmove_bytes
meh_memmove_bytes:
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
	// SysV requires DF clear. Keep the backward overlap path above so the
	// forward string instruction never needs to change it.
	movq %rdx, %rcx
	rep movsb
3:
	retq
.globl meh_memzero_bytes
meh_memzero_bytes:
	movq %rsi, %rcx
	xorl %eax, %eax
	rep stosb
	retq
.globl meh_relocate_frame_chain
meh_relocate_frame_chain:
	# Walk the copied frame chain on the new stack. The saved frame pointers
	# are still old addresses, so they are validated against the old copied
	# range [copyLo, oldTop) (rdi, rdx) and then shifted by delta. rcx is the
	# top of the new stack.
	leaq (%rdi,%r8), %r9
	testq %r8, %r8
	js 4f
	addq %r8, %rsi
	jmp 5f
4:
	movq %r8, %r10
	negq %r10
	subq %r10, %rsi
5:
	cmpq %r9, %rsi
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
.globl meh_relocate_context
meh_relocate_context:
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
	movq 64(%rdi), %r9
	cmpq %rsi, %r9
	jb 9f
	cmpq %rdx, %r9
	jae 9f
	testq %rcx, %rcx
	js 10f
	addq %rcx, %r9
	jmp 11f
10:
	movq %rcx, %r10
	negq %r10
	subq %r10, %r9
11:
	movq %r9, 64(%rdi)
9:
6:
	retq
.globl meh_ctx_switch
.type meh_ctx_switch,@function
meh_ctx_switch:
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
	movq meh_tls_state@GOTTPOFF(%rip), %r10
	movq %fs:16(%r10), %rax
	movq %rax, 64(%rdi)
	movq 0(%rsi), %rbx
	movq 8(%rsi), %rbp
	movq 16(%rsi), %r12
	movq 24(%rsi), %r13
	movq 32(%rsi), %r14
	movq 40(%rsi), %r15
	movq 48(%rsi), %rsp
	movq 56(%rsi), %rax
	movq 64(%rsi), %r11
	movq meh_tls_state@GOTTPOFF(%rip), %r10
	movq %r11, %fs:16(%r10)
	jmp *%rax
.size meh_ctx_switch, .-meh_ctx_switch
.globl meh_ctx_restore
.type meh_ctx_restore,@function
meh_ctx_restore:
	movq 0(%rdi), %rbx
	movq 8(%rdi), %rbp
	movq 16(%rdi), %r12
	movq 24(%rdi), %r13
	movq 32(%rdi), %r14
	movq 40(%rdi), %r15
	movq 48(%rdi), %rsp
	movq 56(%rdi), %rax
	movq 64(%rdi), %r11
	movq meh_tls_state@GOTTPOFF(%rip), %r10
	movq %r11, %fs:16(%r10)
	jmp *%rax
.size meh_ctx_restore, .-meh_ctx_restore
.globl meh_ctx_prepare
meh_ctx_prepare:
	movq %rsi, 0(%rdi)
	subq $8, %rdx
	movq %rdx, 48(%rdi)
	movq %rcx, 56(%rdi)
	movq $0, 40(%rdi)
	movq %r8, 64(%rdi)
	retq
.globl meh_coro_context_sp
.type meh_coro_context_sp,@function
meh_coro_context_sp:
	movq 48(%rdi), %rax
	retq
.size meh_coro_context_sp, .-meh_coro_context_sp
.globl meh_current_sp
meh_current_sp:
	movq %rsp, %rax
	retq
.globl meh_current_fp
meh_current_fp:
	movq %rbp, %rax
	retq
.globl meh_coro_bootstrap
.type meh_coro_bootstrap,@function
meh_coro_bootstrap:
	movq %rbx, %rdi
	jmp mehfn.coroStart
.size meh_coro_bootstrap, .-meh_coro_bootstrap
.globl meh_coro_bootstrap_address
meh_coro_bootstrap_address:
	movq meh_coro_bootstrap@GOTPCREL(%rip), %rax
	retq
.globl meh_coro_worker_thread_address
meh_coro_worker_thread_address:
	movq meh_coro_worker_thread_trampoline@GOTPCREL(%rip), %rax
	retq
.globl meh_coro_worker_thread_trampoline
.type meh_coro_worker_thread_trampoline,@function
meh_coro_worker_thread_trampoline:
	jmp mehfn.coroNativeWorkerThread
.size meh_coro_worker_thread_trampoline, .-meh_coro_worker_thread_trampoline
.globl meh_runtime_entry_adapter
meh_runtime_entry_adapter:
	jmpq *%rdi
.globl meh_runtime_main
meh_runtime_main:
	pushq %r12
	movq %rdi, %r12
	callq mehfn.runtimeStartup
	movq %r12, %rdi
	movq meh_runtime_entry_adapter@GOTPCREL(%rip), %rsi
	callq mehfn.coroRuntimeMain
	popq %r12
	retq
.globl meh_runtime_main_simple
meh_runtime_main_simple:
	pushq %r12
	movq %rdi, %r12
	callq mehfn.runtimeStartup
	callq *%r12
	popq %r12
	retq
.globl meh_morestack
.type meh_morestack,@function
meh_morestack:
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
	call meh_tls_stack_limit_get
	mov %rax, -8(%rbp)
	xorl %edi, %edi
	call meh_tls_stack_limit_set
	// Keep the migration frame on the old stack, but run the policy-side
	// migration on the per-thread emergency stack when the old arena slot is
	// nearly exhausted.
	call meh_tls_alt_stack_get
	testq %rax, %rax
	je 1f
	addq $262144, %rax
	andq $-16, %rax
	movq %rax, %rsp
1:
	mov -64(%rbp), %rdi
	lea -80(%rbp), %rsi
	mov -8(%rbp), %rdx
	call mehfn.coroMorestack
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
.size meh_morestack, .-meh_morestack

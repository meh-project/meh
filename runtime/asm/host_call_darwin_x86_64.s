.text
.subsections_via_symbols
.globl _meh_native_thread_create_host
_meh_native_thread_create_host:
	movq _pthread_create@GOTPCREL(%rip), %r11
	jmp Lmeh_native_host_int
.globl _meh_native_thread_join_host
_meh_native_thread_join_host:
	movq _pthread_join@GOTPCREL(%rip), %r11
	jmp Lmeh_native_host_int
.globl _meh_native_dladdr_host
_meh_native_dladdr_host:
	movq _dladdr@GOTPCREL(%rip), %r11
	jmp Lmeh_native_host_int
.globl _meh_native_flock_host
_meh_native_flock_host:
	movq _flock@GOTPCREL(%rip), %r11
Lmeh_native_host_int:
	subq $8, %rsp
	callq Lmeh_native_host_call
	addq $8, %rsp
	movslq %eax, %rax
	retq
.globl _meh_native_math_host
_meh_native_math_host:
	movq %rdi, %r11
	jmp Lmeh_native_host_call
.globl _meh_native_sha256_host
_meh_native_sha256_host:
	movq _CC_SHA256@GOTPCREL(%rip), %r11
Lmeh_native_host_call:
	// Darwin keeps the active stack limit in the saved context register.
	pushq %rbx
	pushq %r13
	pushq %r15
	movq %rsp, %rbx
	movq %r11, %r13
	testq %r15, %r15
	je 1f
	// The TLV getter can clobber the four forwarded integer arguments.
	pushq %rdi
	pushq %rsi
	pushq %rdx
	pushq %rcx
	// The same bridge forwards two double lanes for libm calls.
	subq $32, %rsp
	movups %xmm0, (%rsp)
	movups %xmm1, 16(%rsp)
	callq _meh_tls_coro_get
	testq %rax, %rax
	je 2f
	movq 8(%rax), %rax
	testq %rax, %rax
	je 2f
	movq 48(%rax), %rax
	testq %rax, %rax
	je 2f
	movups (%rsp), %xmm0
	movups 16(%rsp), %xmm1
	addq $32, %rsp
	popq %rcx
	popq %rdx
	popq %rsi
	popq %rdi
	subq $128, %rax
	andq $-16, %rax
	movq %rax, %rsp
	xorq %r15, %r15
1:
	callq *%r13
	movq %rbx, %rsp
	popq %r15
	popq %r13
	popq %rbx
	retq
2:
	ud2

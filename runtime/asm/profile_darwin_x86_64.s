.text

Lmeh_profile_signal:
	pushq %rbp
	movq %rsp, %rbp
	# ucontext_t.uc_mcontext and the saved x86 thread state's RIP.
	movq 48(%rdx), %r10
	movq 144(%r10), %r10
	movq _var.profileEnabled@GOTPCREL(%rip), %r11
	cmpq $0, (%r11)
	je 9f
	movq _var.profileSamples@GOTPCREL(%rip), %r11
	movq (%r11), %r9
	testq %r9, %r9
	je 9f
	movq _var.profileCount@GOTPCREL(%rip), %r11
	movq $1, %rax
	lock xaddq %rax, (%r11)
	movq _var.profileCapacity@GOTPCREL(%rip), %r11
	movq (%r11), %r11
	cmpq %r11, %rax
	jae 8f
	shlq $3, %rax
	addq %rax, %r9
	movq %r10, (%r9)
	jmp 9f
8:
	jmp 9f
9:
	popq %rbp
	retq

.weak_definition _meh_profile_install
.globl _meh_profile_install
_meh_profile_install:
	pushq %rbp
	movq %rsp, %rbp
	subq $256, %rsp
	movq %rdi, 8(%rsp)
	leaq 16(%rsp), %r10
	xorl %eax, %eax
	movq $19, %rcx
	movq %r10, %rdi
	rep stosq
	leaq Lmeh_profile_signal(%rip), %rax
	movq %rax, 16(%rsp)
	movl $0x41, 28(%rsp)
	movl $27, %edi
	leaq 16(%rsp), %rsi
	xorl %edx, %edx
	# libc supplies Darwin's required signal trampoline.
	callq _sigaction
	testl %eax, %eax
	jne 1f
	xorl %eax, %eax
	movq %rax, 192(%rsp)
	movq %rax, 200(%rsp)
	movq %rax, 208(%rsp)
	movq %rax, 216(%rsp)
	movq 8(%rsp), %rax
	movq $1000000, %rsi
	xorl %edx, %edx
	divq %rsi
	movq %rax, 192(%rsp)
	movq %rdx, 200(%rsp)
	movq %rax, 208(%rsp)
	movq %rdx, 216(%rsp)
	movl $2, %edi
	leaq 192(%rsp), %rsi
	xorl %edx, %edx
	callq _setitimer
	testl %eax, %eax
	jne 1f
	xorl %eax, %eax
	jmp 2f
1:
	movq $-1, %rax
2:
	leave
	retq

.weak_definition _meh_profile_disable
.globl _meh_profile_disable
_meh_profile_disable:
	pushq %rbp
	movq %rsp, %rbp
	subq $32, %rsp
	xorl %eax, %eax
	movq %rax, 0(%rsp)
	movq %rax, 8(%rsp)
	movq %rax, 16(%rsp)
	movq %rax, 24(%rsp)
	movl $2, %edi
	movq %rsp, %rsi
	xorl %edx, %edx
	callq _setitimer
	leave
	retq

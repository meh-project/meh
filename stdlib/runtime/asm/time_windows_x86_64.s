.text
.globl meh_windows_file_time
.seh_proc meh_windows_file_time
meh_windows_file_time:
	subq $40, %rsp
	.seh_stackalloc 40
	.seh_endprologue
	leaq 32(%rsp), %rcx
	call GetSystemTimePreciseAsFileTime
	movq 32(%rsp), %rax
	addq $40, %rsp
	retq
.seh_endproc

.globl meh_monotonic_ns
.seh_proc meh_monotonic_ns
meh_monotonic_ns:
	subq $56, %rsp
	.seh_stackalloc 56
	.seh_endprologue
	leaq 32(%rsp), %rcx
	call QueryPerformanceFrequency
	testl %eax, %eax
	jz clock_failed
	leaq 40(%rsp), %rcx
	call QueryPerformanceCounter
	testl %eax, %eax
	jz clock_failed
	# Use the full product so the conversion keeps nanosecond precision.
	movq 40(%rsp), %rax
	movl $1000000000, %ecx
	mulq %rcx
	movq 32(%rsp), %rcx
	cmpq %rcx, %rdx
	jae clock_failed
	divq %rcx
	addq $56, %rsp
	retq
clock_failed:
	xorl %eax, %eax
	addq $56, %rsp
	retq
.seh_endproc

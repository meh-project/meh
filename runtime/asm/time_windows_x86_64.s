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

.globl meh_windows_local_offset_ticks
.seh_proc meh_windows_local_offset_ticks
meh_windows_local_offset_ticks:
	subq $264, %rsp
	.seh_stackalloc 264
	.seh_endprologue
	movq %rcx, 32(%rsp)
	movq %rdx, 80(%rsp)
	leaq 32(%rsp), %rcx
	leaq 48(%rsp), %rdx
	callq FileTimeToSystemTime
	testl %eax, %eax
	jz .Llocal_time_failed
	movq 80(%rsp), %rcx
	testq %rcx, %rcx
	jz .Llocal_time_year
	callq windows_convert_local_time
	jmp .Llocal_time_encode

.Llocal_time_year:
	movl 48(%rsp), %ecx
	andl $65535, %ecx
	xorl %edx, %edx
	leaq 88(%rsp), %r8
	callq GetTimeZoneInformationForYear
	xorl %ecx, %ecx
	testl %eax, %eax
	jz .Llocal_time_current
	leaq 88(%rsp), %rcx
	callq windows_convert_local_time
	testl %eax, %eax
	jz .Llocal_time_failed

	# At a year boundary, use the rules for the resulting local year.
	movl 64(%rsp), %ecx
	andl $65535, %ecx
	movl 48(%rsp), %eax
	andl $65535, %eax
	cmpl %eax, %ecx
	je .Llocal_time_ready
	xorl %edx, %edx
	leaq 88(%rsp), %r8
	callq GetTimeZoneInformationForYear
	testl %eax, %eax
	jz .Llocal_time_ready
	leaq 88(%rsp), %rcx
.Llocal_time_current:
	callq windows_convert_local_time
.Llocal_time_encode:
	testl %eax, %eax
	jz .Llocal_time_failed
.Llocal_time_ready:
	# Interpret the local calendar fields as UTC to recover their offset.
	leaq 64(%rsp), %rcx
	leaq 40(%rsp), %rdx
	callq SystemTimeToFileTime
	testl %eax, %eax
	jz .Llocal_time_failed
	movq 40(%rsp), %rax
	subq 32(%rsp), %rax
	addq $264, %rsp
	retq
.Llocal_time_failed:
	xorl %eax, %eax
	addq $264, %rsp
	retq
.seh_endproc

windows_convert_local_time:
	# The enclosing frame supplies Win64 shadow space for this tail call.
	leaq 56(%rsp), %rdx
	leaq 72(%rsp), %r8
	jmp SystemTimeToTzSpecificLocalTime

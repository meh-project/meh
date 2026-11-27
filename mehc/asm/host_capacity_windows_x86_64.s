.text
.globl meh_windows_memory_headroom
.seh_proc meh_windows_memory_headroom
meh_windows_memory_headroom:
	subq $104, %rsp
	.seh_stackalloc 104
	.seh_endprologue
	# MEMORYSTATUSEX follows the call's 32-byte shadow space.
	movl $64, 32(%rsp)
	leaq 32(%rsp), %rcx
	call GlobalMemoryStatusEx
	testl %eax, %eax
	jz meh_win_memory_unavailable
	# Budget against both available physical memory and commit headroom.
	movq 48(%rsp), %rax
	movq 64(%rsp), %rcx
	cmpq %rcx, %rax
	jbe meh_win_memory_ready
	movq %rcx, %rax
meh_win_memory_ready:
	testq %rax, %rax
	jns meh_win_memory_done
	movabsq $0x7fffffffffffffff, %rax
	jmp meh_win_memory_done
meh_win_memory_unavailable:
	xorl %eax, %eax
meh_win_memory_done:
	addq $104, %rsp
	retq
.seh_endproc

.globl meh_native_processor_count
.seh_proc meh_native_processor_count
meh_native_processor_count:
	subq $40, %rsp
	.seh_stackalloc 40
	.seh_endprologue
	movl $65535, %ecx
	call GetActiveProcessorCount
	movl %eax, %eax
	addq $40, %rsp
	retq
.seh_endproc

.text
.globl meh_process_peak_rss
.seh_proc meh_process_peak_rss
meh_process_peak_rss:
	subq $104, %rsp
	.seh_stackalloc 104
	.seh_endprologue
	callq GetCurrentProcess
	movq %rax, %rcx
	leaq 32(%rsp), %rdx
	movl $72, %r8d
	movl %r8d, (%rdx)
	callq K32GetProcessMemoryInfo
	testl %eax, %eax
	jz .Lprocess_memory_done
	movq 40(%rsp), %rax
.Lprocess_memory_done:
	addq $104, %rsp
	retq
.seh_endproc

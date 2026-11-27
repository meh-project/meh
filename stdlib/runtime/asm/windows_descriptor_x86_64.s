.text
.globl meh_windows_descriptor_table
meh_windows_descriptor_table:
	leaq windows_descriptor_table(%rip), %rax
	retq

.globl meh_windows_duplicate_handle
.seh_proc meh_windows_duplicate_handle
meh_windows_duplicate_handle:
	subq $72, %rsp
	.seh_stackalloc 72
	.seh_endprologue
	movq %rcx, 56(%rsp)
	movl %edx, 64(%rsp)
	callq GetCurrentProcess
	movq %rax, %rcx
	movq 56(%rsp), %rdx
	movq %rax, %r8
	movq $0, 32(%rsp)
	movl 64(%rsp), %eax
	movl %eax, 40(%rsp)
	movl $2, 48(%rsp)
	# The seventh argument occupies offset 48. Reuse the source-handle
	# slot as output after loading it into RDX.
	leaq 56(%rsp), %r9
	callq DuplicateHandle
	testl %eax, %eax
	jz .Lduplicate_failed
	movq 56(%rsp), %rax
	jmp .Lduplicate_done
.Lduplicate_failed:
	xorl %eax, %eax
.Lduplicate_done:
	addq $72, %rsp
	retq
.seh_endproc

.globl meh_windows_set_pipe_mode
.seh_proc meh_windows_set_pipe_mode
meh_windows_set_pipe_mode:
	subq $40, %rsp
	.seh_stackalloc 40
	.seh_endprologue
	movl %edx, 32(%rsp)
	leaq 32(%rsp), %rdx
	xorl %r8d, %r8d
	xorl %r9d, %r9d
	callq SetNamedPipeHandleState
	addq $40, %rsp
	retq
.seh_endproc

.globl meh_windows_pipe_mode
.seh_proc meh_windows_pipe_mode
meh_windows_pipe_mode:
	subq $72, %rsp
	.seh_stackalloc 72
	.seh_endprologue
	xorl %r8d, %r8d
	xorl %r9d, %r9d
	movq $0, 32(%rsp)
	movq $0, 40(%rsp)
	movq $0, 48(%rsp)
	# Use a separate output word beyond the three stack arguments.
	leaq 56(%rsp), %rdx
	callq GetNamedPipeHandleStateW
	testl %eax, %eax
	jz .Lpipe_mode_error
	movl 56(%rsp), %eax
	jmp .Lpipe_mode_done
.Lpipe_mode_error:
	callq GetLastError
	negq %rax
.Lpipe_mode_done:
	addq $72, %rsp
	retq
.seh_endproc

.data
.p2align 3
windows_descriptor_table:
	.quad 0, 0, 0, 0

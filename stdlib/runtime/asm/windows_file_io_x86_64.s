.text
.globl meh_windows_read_file
.seh_proc meh_windows_read_file
meh_windows_read_file:
	subq $56, %rsp
	.seh_stackalloc 56
	.seh_endprologue
	leaq 40(%rsp), %r9
	movq $0, 32(%rsp)
	callq ReadFile
	testl %eax, %eax
	jz .Lread_error
	movl 40(%rsp), %eax
	jmp .Lread_done
.Lread_error:
	callq GetLastError
	cmpl $38, %eax
	je .Lread_eof
	cmpl $109, %eax
	je .Lread_eof
	negq %rax
	jmp .Lread_done
.Lread_eof:
	xorl %eax, %eax
.Lread_done:
	addq $56, %rsp
	retq
.seh_endproc

.globl meh_windows_lock_cache_file
.seh_proc meh_windows_lock_cache_file
meh_windows_lock_cache_file:
	subq $88, %rsp
	.seh_stackalloc 88
	.seh_endprologue
	# Lock a single byte of the dedicated cache lock file. OVERLAPPED
	# starts at zero and the descriptor was opened for synchronous I/O.
	movq $0, 48(%rsp)
	movq $0, 56(%rsp)
	movq $0, 64(%rsp)
	movq $0, 72(%rsp)
	leaq 48(%rsp), %rax
	movq %rax, 40(%rsp)
	movq $0, 32(%rsp)
	xorl %r8d, %r8d
	movl $1, %r9d
	callq LockFileEx
	testl %eax, %eax
	jnz .Lcache_lock_done
	callq GetLastError
	negq %rax
	addq $88, %rsp
	retq
.Lcache_lock_done:
	xorl %eax, %eax
	addq $88, %rsp
	retq
.seh_endproc

.globl meh_windows_write_file
.seh_proc meh_windows_write_file
meh_windows_write_file:
	subq $56, %rsp
	.seh_stackalloc 56
	.seh_endprologue
	leaq 40(%rsp), %r9
	movq $0, 32(%rsp)
	callq WriteFile
	testl %eax, %eax
	jz .Lwrite_error
	movl 40(%rsp), %eax
	jmp .Lwrite_done
.Lwrite_error:
	callq GetLastError
	negq %rax
.Lwrite_done:
	addq $56, %rsp
	retq
.seh_endproc

.globl meh_windows_seek_file
.seh_proc meh_windows_seek_file
meh_windows_seek_file:
	subq $40, %rsp
	.seh_stackalloc 40
	.seh_endprologue
	movl %r8d, %r9d
	leaq 32(%rsp), %r8
	callq SetFilePointerEx
	testl %eax, %eax
	jz .Lseek_error
	movq 32(%rsp), %rax
	jmp .Lseek_done
.Lseek_error:
	callq GetLastError
	negq %rax
.Lseek_done:
	addq $40, %rsp
	retq
.seh_endproc

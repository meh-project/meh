.text
.globl meh_windows_write
.seh_proc meh_windows_write
meh_windows_write:
	subq $56, %rsp
	.seh_stackalloc 56
	.seh_endprologue
	cmpq $2, %rcx
	ja .Lstandard_bad_descriptor
	movq %rdx, 32(%rsp)
	movq %r8, 40(%rsp)
	movl $-10, %eax
	subl %ecx, %eax
	movl %eax, %ecx
	call GetStdHandle
	movq %rax, %rcx
	movq 32(%rsp), %rdx
	movq 40(%rsp), %r8
	callq meh_windows_write_handle
	jmp .Lstandard_write_done
.Lstandard_bad_descriptor:
	movq $-9, %rax
.Lstandard_write_done:
	addq $56, %rsp
	retq
.seh_endproc

.globl meh_windows_write_handle
.seh_proc meh_windows_write_handle
meh_windows_write_handle:
	subq $1128, %rsp
	.seh_stackalloc 1128
	.seh_endprologue
	testq %r8, %r8
	js meh_win_write_invalid
	jz meh_win_write_empty
	testq %rdx, %rdx
	jz meh_win_write_invalid
	movq %rdx, 48(%rsp)
	movq %r8, 56(%rsp)
	testq %rcx, %rcx
	jz meh_win_write_bad_handle
	cmpq $-1, %rcx
	je meh_win_write_bad_handle
	movq %rcx, 64(%rsp)
	leaq 76(%rsp), %rdx
	call GetConsoleMode
	testl %eax, %eax
	jz meh_win_write_file

	# Convert a bounded UTF-8 prefix without splitting a code point.
	movq 48(%rsp), %r8
	movq 56(%rsp), %r9
	cmpq $512, %r9
	jbe meh_win_write_convert
	movl $512, %r9d
meh_win_write_boundary:
	movzbl (%r8,%r9,1), %eax
	andl $192, %eax
	cmpl $128, %eax
	jne meh_win_write_convert
	subl $1, %r9d
	jz meh_win_write_file
	jmp meh_win_write_boundary
meh_win_write_convert:
	movl %r9d, 84(%rsp)
	leaq 96(%rsp), %rax
	movq %rax, 32(%rsp)
	movq $512, 40(%rsp)
	movl $65001, %ecx
	movl $8, %edx
	call MultiByteToWideChar
	testl %eax, %eax
	jz meh_win_write_file
	movl %eax, 80(%rsp)
	movl $0, 88(%rsp)

meh_win_write_console:
	movq 64(%rsp), %rcx
	movl 88(%rsp), %r10d
	leaq 96(%rsp,%r10,2), %rdx
	movl 80(%rsp), %r8d
	leaq 72(%rsp), %r9
	movq $0, 32(%rsp)
	movl $0, 72(%rsp)
	call WriteConsoleW
	testl %eax, %eax
	jz meh_win_write_error
	movl 72(%rsp), %eax
	testl %eax, %eax
	jz meh_win_write_error
	cmpl 80(%rsp), %eax
	ja meh_win_write_error
	addl %eax, 88(%rsp)
	subl %eax, 80(%rsp)
	jnz meh_win_write_console
	movl 84(%rsp), %eax
	jmp meh_win_write_done

meh_win_write_file:
	movq 64(%rsp), %rcx
	movq 48(%rsp), %rdx
	movq 56(%rsp), %r8
	cmpq $65536, %r8
	jbe meh_win_write_file_call
	movl $65536, %r8d
meh_win_write_file_call:
	leaq 72(%rsp), %r9
	movq $0, 32(%rsp)
	call WriteFile
	testl %eax, %eax
	jz meh_win_write_error
	movl 72(%rsp), %eax
	jmp meh_win_write_done

meh_win_write_empty:
	xorl %eax, %eax
	jmp meh_win_write_done
meh_win_write_bad_handle:
	movq $-9, %rax
	jmp meh_win_write_done
meh_win_write_invalid:
	movq $-22, %rax
	jmp meh_win_write_done
meh_win_write_error:
	movq $-5, %rax
meh_win_write_done:
	addq $1128, %rsp
	retq
.seh_endproc

.globl meh_windows_exit
meh_windows_exit:
	jmp ExitProcess

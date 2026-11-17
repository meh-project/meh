.text
.globl run_open_callable
.type run_open_callable,@function
run_open_callable:
	push %rbp
	push %rbx
	push %r12
	push %r13
	push %r14
	push %r15
	mov %rsp,host_sp(%rip)
	mov %rdi,%r12
	mov %rsi,%r13
	mov moving_top(%rip),%rsp
	xor %ebp,%ebp
	mov %r13,%rdi
	call makers.MakeReader
	mov %rax,%rdi
	mov %rdx,%rsi
	mov %r12,%rdx
	call readers.ReadFn
	mov host_sp(%rip),%rsp
	pop %r15
	pop %r14
	pop %r13
	pop %r12
	pop %rbx
	pop %rbp
	ret
.size run_open_callable,.-run_open_callable

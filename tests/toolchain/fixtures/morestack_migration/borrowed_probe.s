.text
.globl run_borrowed_alias
.type run_borrowed_alias,@function
run_borrowed_alias:
 push %rbp
 push %rbx
 push %r12
 push %r13
 push %r14
 push %r15
 mov %rsp,host_sp(%rip)
 mov moving_top(%rip),%rsp
 xor %ebp,%ebp
 call check_borrowed_alias
 mov host_sp(%rip),%rsp
 pop %r15
 pop %r14
 pop %r13
 pop %r12
 pop %rbx
 pop %rbp
 ret
.size run_borrowed_alias,.-run_borrowed_alias

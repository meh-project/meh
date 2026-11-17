.text
.globl run_source_diagnostic
.type run_source_diagnostic,@function
run_source_diagnostic:
 push %rbp
 push %rbx
 push %r12
 push %r13
 push %r14
 push %r15
 mov %rsp,host_sp(%rip)
 mov moving_top(%rip),%rsp
 xor %ebp,%ebp
 call source_stack_path
 ud2
.size run_source_diagnostic,.-run_source_diagnostic

.text
.globl run_environment
run_environment:
 push %rbp
 push %rbx
 push %r12
 push %r13
 push %r14
 push %r15
 mov %rsp,host_sp(%rip)
 mov moving_top(%rip),%rsp
 xor %ebp,%ebp
 sub $32,%rsp
 movq $0,(%rsp)
 movq $0,8(%rsp)
 mov moving_bait(%rip),%rax
 mov %rax,16(%rsp)
 mov %rsp,%rdi
 mov environment_key(%rip),%rsi
 mov environment_operation(%rip),%rax
 cmp $1,%rax
 je 1f
 cmp $2,%rax
 je 2f
 call mehfn.envGetInto
 jmp 3f
1:
 mov %rsi,%rdx
 call mehfn.runtimeEnvSetInto
 jmp 3f
2:
 call mehfn.runtimeEnvUnsetInto
3:
 mov (%rsp),%rax
 mov %rax,environment_value(%rip)
 mov 8(%rsp),%rax
 mov %rax,environment_found(%rip)
 mov 16(%rsp),%rax
 mov %rax,environment_marker(%rip)
 mov host_sp(%rip),%rsp
 pop %r15
 pop %r14
 pop %r13
 pop %r12
 pop %rbx
 pop %rbp
 ret
.globl environment_migrate
environment_migrate:
 push %rbp
 mov %rsp,%rbp
 mov $1024,%edi
 call meh_morestack
 mov %rbp,%rsp
 pop %rbp
 ret
.globl mehfn.coroRootsPush
mehfn.coroRootsPush:
 jmp rootabi.RootPush
.globl mehfn.coroRootsPop
mehfn.coroRootsPop:
 jmp rootabi.RootPop

.text
.globl run_map
run_map:
 push %rbp
 push %rbx
 push %r12
 push %r13
 push %r14
 push %r15
 mov %rsp,host_sp(%rip)
 mov %rdi,map_argument(%rip)
 mov moving_top(%rip),%rsp
 xor %ebp,%ebp
 sub $32,%rsp
 movq $7,(%rsp)
 mov moving_bait(%rip),%rax
 mov %rax,8(%rsp)
 mov map_argument(%rip),%rdi
 mov %rsp,%rsi
 lea 8(%rsp),%rdx
 call mehfn.mapSet
 mov host_sp(%rip),%rsp
 pop %r15
 pop %r14
 pop %r13
 pop %r12
 pop %rbx
 pop %rbp
 ret
.globl map_callback
map_callback:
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
.bss
.p2align 3
map_argument:
 .quad 0

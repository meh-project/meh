.text
.globl run_collection
run_collection:
 push %rbp
 push %rbx
 push %r12
 push %r13
 push %r14
 push %r15
 mov %rsp,host_sp(%rip)
 mov %rdi,collection_target(%rip)
 mov moving_top(%rip),%rsp
 xor %ebp,%ebp
 sub $32,%rsp
 mov collection_initial(%rip),%rax
 mov %rax,(%rsp)
 mov collection_initial+8(%rip),%rax
 mov %rax,8(%rsp)
 mov collection_initial+16(%rip),%rax
 mov %rax,16(%rsp)
 mov collection_initial+24(%rip),%rax
 mov %rax,24(%rsp)
 mov collection_args(%rip),%rdi
 mov collection_kinds(%rip),%rax
 test %rax,%rax
 je 1f
 dec %rax
 lea (%rsp,%rax,8),%rdi
1:
 mov collection_args+8(%rip),%rsi
 mov collection_kinds+8(%rip),%rax
 test %rax,%rax
 je 2f
 dec %rax
 lea (%rsp,%rax,8),%rsi
2:
 mov collection_args+16(%rip),%rdx
 mov collection_kinds+16(%rip),%rax
 test %rax,%rax
 je 3f
 dec %rax
 lea (%rsp,%rax,8),%rdx
3:
 mov collection_args+24(%rip),%rcx
 mov collection_kinds+24(%rip),%rax
 test %rax,%rax
 je 4f
 dec %rax
 lea (%rsp,%rax,8),%rcx
4:
 call *collection_target(%rip)
 mov %rax,collection_result(%rip)
 mov (%rsp),%rax
 mov %rax,collection_output(%rip)
 mov 8(%rsp),%rax
 mov %rax,collection_output+8(%rip)
 mov 16(%rsp),%rax
 mov %rax,collection_output+16(%rip)
 mov 24(%rsp),%rax
 mov %rax,collection_output+24(%rip)
 mov host_sp(%rip),%rsp
 pop %r15
 pop %r14
 pop %r13
 pop %r12
 pop %rbx
 pop %rbp
 ret
.globl mehfn.coroRootsPush
mehfn.coroRootsPush:
 push %rbp
 mov %rsp,%rbp
 call rootabi.RootPush
 call collection_needs_move
 test %eax,%eax
 je 5f
 mov $1024,%edi
 call meh_morestack
5:
 mov %rbp,%rsp
 pop %rbp
 ret
.globl mehfn.coroRootsPop
mehfn.coroRootsPop:
 jmp rootabi.RootPop
.bss
.p2align 3
collection_target:
 .quad 0
.text
.globl mapGrow
mapGrow:
 jmp mehfn.mapGrow
.globl mapNilDeref
mapNilDeref:
 jmp mehfn.mapNilDeref
.globl setGrow
setGrow:
 jmp mehfn.setGrow
.globl trapWrite
trapWrite:
 jmp mehfn.trapWrite
.globl runtimeAbort
runtimeAbort:
 jmp mehfn.runtimeAbort

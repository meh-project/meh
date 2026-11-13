.text
.globl Frees
.type Frees,@function
Frees:
 movq record_frees(%rip),%rax
 ret
.size Frees,.-Frees
.globl mehfn.runtimeRawFree
.type mehfn.runtimeRawFree,@function
mehfn.runtimeRawFree:
 mov %rsp,%r11
 and $15,%r11
 cmp $8,%r11
 jne 1f
 lea __meh_heap_start(%rip),%r11
 cmp %r11,%rdi
 jb 1f
 lea __meh_heap_end(%rip),%r11
 cmp %r11,%rdi
 jae 1f
 mov %rdi,%rax
 lea __meh_heap_start(%rip),%r11
 sub %r11,%rax
 test $31,%rax
 jne 1f
 incq record_frees(%rip)
 mov $99,%eax
 pxor %xmm0,%xmm0
 ret
1:
 mov $94,%edi
 mov $231,%eax
 syscall
 ud2
.size mehfn.runtimeRawFree,.-mehfn.runtimeRawFree
.bss
.balign 8
record_frees: .zero 8
.section .note.GNU-stack,"",@progbits

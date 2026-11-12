.text
.globl Frees
.type Frees,@function
Frees:
 mov %rsp,%r11
 and $15,%r11
 cmp $8,%r11
 jne 1f
 movq startup_frees(%rip),%rax
 ret
.size Frees,.-Frees
.globl LastFree
.type LastFree,@function
LastFree:
 movq startup_last(%rip),%rax
 ret
.size LastFree,.-LastFree
.globl mehfn.runtimeRawFree
.type mehfn.runtimeRawFree,@function
mehfn.runtimeRawFree:
 mov %rsp,%r11
 and $15,%r11
 cmp $8,%r11
 jne 1f
 test %rdi,%rdi
 je 1f
 cmpl $0,(%rdi)
 jne 1f
 incq startup_frees(%rip)
 movq %rdi,startup_last(%rip)
 mov $99,%eax
 pxor %xmm0,%xmm0
 ret
1:
 mov $93,%edi
 mov $231,%eax
 syscall
 ud2
.size mehfn.runtimeRawFree,.-mehfn.runtimeRawFree
.bss
.balign 8
startup_frees: .zero 8
startup_last: .zero 8
.section .note.GNU-stack,"",@progbits

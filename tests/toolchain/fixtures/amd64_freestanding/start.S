.section .text._start,"ax",@progbits
.globl _start
.type _start,@function
_start:
 xor %ebp,%ebp
 and $-16,%rsp
 call mehfn.KernelMain
 mov %eax,%edi
 mov $231,%eax
 syscall
 ud2
.size _start,.-_start
.section .note.GNU-stack,"",@progbits
.section .text.alternate_start,"ax",@progbits
.globl alternate_start
.type alternate_start,@function
alternate_start:
 jmp _start
.size alternate_start,.-alternate_start

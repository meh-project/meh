.section .text.start,"ax",@progbits
.globl _start
.type _start,@function
_start:
call replaceable
call weak_caller
movl %eax,%edi
movl $60,%eax
syscall
.size _start,.-_start
.section .text.definition,"ax",@progbits
.globl replaceable,weak_caller
.type replaceable,@function
replaceable:
movl $42,%eax
ret
.size replaceable,.-replaceable
.type weak_caller,@function
weak_caller:
jmp weak_target
.size weak_caller,.-weak_caller
.weak weak_target
.hidden weak_target
.type weak_target,@function
weak_target:
movl $19,%eax
ret
.size weak_target,.-weak_target
.section .text.unused,"ax",@progbits
.globl unused
.type unused,@function
unused:
movl $99,%eax
ret
.size unused,.-unused
.section .note.GNU-stack,"",@progbits

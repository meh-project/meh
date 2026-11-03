.section .text.start,"ax",@progbits
.globl _start
.type _start,@function
_start:
bl replaceable
bl weak_caller
mov x8,#93
svc #0
.size _start,.-_start
.section .text.definition,"ax",@progbits
.globl replaceable,weak_caller
.type replaceable,@function
replaceable:
mov x0,#42
ret
.size replaceable,.-replaceable
.type weak_caller,@function
weak_caller:
b weak_target
.size weak_caller,.-weak_caller
.weak weak_target
.hidden weak_target
.type weak_target,@function
weak_target:
mov x0,#19
ret
.size weak_target,.-weak_target
.section .text.unused,"ax",@progbits
.globl unused
.type unused,@function
unused:
mov x0,#99
ret
.size unused,.-unused
.section .note.GNU-stack,"",@progbits

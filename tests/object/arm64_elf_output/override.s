.text
.globl weak_target
.type weak_target,@function
weak_target:
mov x0,#87
ret
.size weak_target,.-weak_target
.section .note.GNU-stack,"",@progbits

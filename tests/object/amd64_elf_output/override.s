.text
.globl weak_target
.type weak_target,@function
weak_target:
movl $87,%eax
ret
.size weak_target,.-weak_target
.section .note.GNU-stack,"",@progbits

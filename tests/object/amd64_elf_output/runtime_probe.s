.text
.globl alignment_probe
.type alignment_probe,@function
alignment_probe:
movq %rsp,%rax
andl $15,%eax
ret
.size alignment_probe,.-alignment_probe
.section .note.GNU-stack,"",@progbits

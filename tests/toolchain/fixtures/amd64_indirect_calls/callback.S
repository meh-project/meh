.section .bss
.p2align 3
.globl CallbackState
CallbackState:
.zero 32
.text
.globl ClobberCallback
.type ClobberCallback,@function
ClobberCallback:
 movq %rsp,%rax
 andq $15,%rax
 cmpq $8,%rax
 je 1f
 movq $1,24(%rdi)
1:
 movabsq $0x8000000000001001,%rax
 xorq %rax,0(%rdi)
 addq $1,8(%rdi)
 imulq $10,16(%rdi),%rax
 addq $3,%rax
 movq %rax,16(%rdi)
 movq $101,%rax
 movq $103,%rcx
 movq $107,%rdx
 movq $109,%rsi
 movq $113,%rdi
 movq $127,%r8
 movq $131,%r9
 movq $137,%r10
 movq $139,%r11
 pxor %xmm0,%xmm0
 pxor %xmm1,%xmm1
 pxor %xmm2,%xmm2
 pxor %xmm3,%xmm3
 pxor %xmm4,%xmm4
 pxor %xmm5,%xmm5
 pxor %xmm6,%xmm6
 pxor %xmm7,%xmm7
 pxor %xmm8,%xmm8
 pxor %xmm9,%xmm9
 pxor %xmm10,%xmm10
 pxor %xmm11,%xmm11
 pxor %xmm12,%xmm12
 pxor %xmm13,%xmm13
 pxor %xmm14,%xmm14
 pxor %xmm15,%xmm15
 stc
 ret
.size ClobberCallback,.-ClobberCallback
.section .note.GNU-stack,"",@progbits

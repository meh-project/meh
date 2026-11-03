.text
.globl answer, call_provider, address
.type answer,@function
answer:
.cfi_startproc
movl $42, %eax
retq
.cfi_endproc
.size answer, .-answer
.type call_provider,@function
call_provider:
jmp provider@PLT
.size call_provider, .-call_provider
.type address,@function
address:
leaq value(%rip), %rax
retq
.size address, .-address
.data
.globl pointer
.type pointer,@object
pointer:
.quad value - 7
.size pointer, 8
.quad value - 9223372036854775808
.quad value + 9223372036854775807
.long value@GOTPCREL
.long tls@TPOFF
.weak weak_value
.hidden weak_value
.type weak_value,@object
weak_value:
.quad 19
.size weak_value, 8
.bss
.p2align 3
.globl zero_value
.type zero_value,@object
zero_value:
.zero 32
.size zero_value, 32
.section .tdata,"awT",@progbits
.globl tls
.type tls,@tls_object
tls:
.quad 73
.size tls, 8
.section .debug_str,"MS",@progbits,1
.asciz "elf64 controls"
.section .note.GNU-stack,"",@progbits

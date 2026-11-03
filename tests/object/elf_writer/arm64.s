.text
.globl answer, call_provider, address
.type answer,@function
answer:
.cfi_startproc
mov w0, #42
ret
.cfi_endproc
.size answer, .-answer
.type call_provider,@function
call_provider:
b provider
.size call_provider, .-call_provider
.type address,@function
address:
adrp x0, value
add x0, x0, :lo12:value
ret
.size address, .-address
adrp x1, :got:value
ldr x1, [x1, :got_lo12:value]
add x0, x0, :tprel_hi12:tls
add x0, x0, :tprel_lo12_nc:tls
.data
.globl pointer
.type pointer,@object
pointer:
.xword value - 7
.size pointer, 8
.xword value - 9223372036854775808
.xword value + 9223372036854775807
.weak weak_value
.hidden weak_value
.type weak_value,@object
weak_value:
.xword 19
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
.xword 73
.size tls, 8
.section .debug_str,"MS",@progbits,1
.asciz "elf64 controls"
.section .note.GNU-stack,"",@progbits

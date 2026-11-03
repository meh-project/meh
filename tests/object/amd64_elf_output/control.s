.text
.globl read_value, address, call_value, got_value, local_path, tls_offset
.type read_value,@function
read_value:
movq value(%rip),%rax
ret
.size read_value,.-read_value
.type address,@function
address:
leaq value+8(%rip),%rax
ret
.size address,.-address
.type call_value,@function
call_value:
jmp provider@PLT
.size call_value,.-call_value
.type got_value,@function
got_value:
movq value@GOTPCREL(%rip),%rax
movq (%rax),%rax
ret
.size got_value,.-got_value
.type local_path,@function
local_path:
jmp .Lreturn
.zero 128
.Lreturn:
movl $42,%eax
ret
.size local_path,.-local_path
.type tls_offset,@function
tls_offset:
movq tls@GOTTPOFF(%rip),%rax
ret
.size tls_offset,.-tls_offset
.data
.globl pointer, difference64, difference32
.type pointer,@object
pointer:
.quad value-7
.size pointer,8
.type difference64,@object
difference64:
.Lnegative64:
.quad value-.Lnegative64+7
.size difference64,8
.type difference32,@object
difference32:
.Lnegative32:
.long value-.Lnegative32-7
.size difference32,4
.long value-.Lnegative64+1
.long value@GOTPCREL
.long tls@GOTTPOFF
.long tls@TPOFF
.quad tls@TPOFF
.long tls@DTPOFF
.quad tls@DTPOFF
.quad value-9223372036854775808
.quad value+9223372036854775807
.weak weak_value
.hidden weak_value
.type weak_value,@object
weak_value:
.quad 19
.size weak_value,8
.bss
.p2align 3
.globl zero_value
.type zero_value,@object
zero_value:
.zero 32
.size zero_value,32
.section .tdata,"awT",@progbits
.globl tls
.type tls,@tls_object
tls:
.quad 73
.size tls,8
.section .debug_str,"MS",@progbits,1
.asciz "structured amd64"
.section .debug_addr,"",@progbits
.long 12
.short 5
.byte 8,0
.quad .Lreturn
.section .note.GNU-stack,"",@progbits

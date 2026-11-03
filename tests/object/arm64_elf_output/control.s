.text
.globl read_value,address,call_value,normal_call,got_address,tls_offset,tls_descriptor,local_path,literal_cross
.type read_value,@function
read_value:
adrp x0,value
ldr x0,[x0,:lo12:value]
ret
.type address,@function
address:
adrp x0,value+4104
add x0,x0,:lo12:value+4104
ret
.type call_value,@function
call_value:
b provider
.type normal_call,@function
normal_call:
stp x29,x30,[sp,#-16]!
mov x29,sp
bl provider
ldp x29,x30,[sp],#16
ret
.type got_address,@function
got_address:
adrp x0,:got:value
ldr x0,[x0,:got_lo12:value]
ret
.type tls_offset,@function
tls_offset:
adrp x0,:gottprel:tls
ldr x0,[x0,:gottprel_lo12:tls]
ret
.type tls_descriptor,@function
tls_descriptor:
stp x29,x30,[sp,#-16]!
mov x29,sp
adrp x0,:tlsdesc:tls
ldr x1,[x0,:tlsdesc_lo12:tls]
add x0,x0,:tlsdesc_lo12:tls
.tlsdesccall tls
blr x1
ldp x29,x30,[sp],#16
ret
.type local_path,@function
local_path:
b .Ldone
.zero 4
.Ldone:
adr x0,.Lliteral
ldr x1,.Lliteral
cbz w0,.Ldone
tbz w0,#1,.Ldone
ret
.balign 8,0
.Lliteral:
.xword 42
.type literal_cross,@function
literal_cross:
ldr x0,remote_value
adr x1,remote_value+1
ret
b.eq external_condition
cbz x0,external_condition
tbz x0,#1,external_condition
.section .text.scaled,"ax",@progbits
ldrb w1,[x0,:lo12:value+1]
ldrh w1,[x0,:lo12:value+2]
ldr w1,[x0,:lo12:value+4]
ldr x1,[x0,:lo12:value+8]
ldr q1,[x0,:lo12:value+16]
adrp x1,value-8
add x1,x1,:lo12:value-8
.data
.globl pointer,difference64,difference32
.type pointer,@object
pointer:
.xword value-7
.size pointer,8
.word value+3
.type difference64,@object
difference64:
.Lnegative64:
.xword value-.Lnegative64+7
.size difference64,8
.type difference32,@object
difference32:
.Lnegative32:
.word value-.Lnegative32-7
.size difference32,4
.word value-.Lnegative64+1
.xword value-9223372036854775808
.xword value+9223372036854775807
.weak weak_value
.hidden weak_value
.type weak_value,@object
weak_value:
.xword 19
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
.xword 73
.size tls,8
.section .rodata,"a",@progbits
.p2align 3
.globl remote_value
.type remote_value,@object
remote_value:
.xword 123
.size remote_value,8
.section .debug_str,"MS",@progbits,1
.asciz "structured arm64"
.section .debug_addr,"",@progbits
.word 12
.hword 5
.byte 8,0
.xword .Lliteral
.section .note.GNU-stack,"",@progbits

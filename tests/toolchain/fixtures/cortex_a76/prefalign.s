.text
.file 1 "prefalign.s"
mov x0, x0
.prefalign 6, .Lshort_end, nop
.globl short_body
.type short_body, %function
short_body:
.cfi_startproc
.loc 1 8 0
ret
.cfi_endproc
.Lshort_end:
.size short_body, .Lshort_end - short_body

.prefalign 4, .Lcapped_end, nop
.globl capped_body
.type capped_body, %function
capped_body:
.cfi_startproc
.loc 1 20 0
stp x29, x30, [sp, #-16]!
.cfi_def_cfa_offset 16
.cfi_offset x30, -8
bl external_call
.p2align 3
.loc 1 26 0
ldp x29, x30, [sp], #16
.cfi_def_cfa_offset 0
mov x0, x0
mov x0, x0
ret
.cfi_endproc
.Lcapped_end:
.size capped_body, .Lcapped_end - capped_body

// Without the hint, the intervening alignment makes the body 12 bytes.
// Padding to 16 shortens it to 8. The hint must retain 16-byte alignment.
.prefalign 5, .Lrelax_end, nop
.globl relaxing_body
.type relaxing_body, %function
relaxing_body:
mov x0, x0
.p2align 4, , 8
ret
.Lrelax_end:
.size relaxing_body, .Lrelax_end - relaxing_body

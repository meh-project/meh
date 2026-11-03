.text
.globl _run_stack_case
_run_stack_case:
 sub sp, sp, #96
 stp x19, x20, [sp]
 stp x21, x22, [sp, #16]
 stp x23, x24, [sp, #32]
 stp x25, x26, [sp, #48]
 stp x27, x28, [sp, #64]
 stp x29, x30, [sp, #80]
 add x29, sp, #80
 mov x25, x0
 mov x19, sp
 mov x20, x29
 mov x23, #0
 mov x24, #0
 mov x28, #0
 cbz x25, Lseed
 sub x28, sp, #784
 cmp x25, #1
 b.eq Lseed
 sub x28, sp, #783
 cmp x25, #2
 b.eq Lseed
 add x28, sp, #16
 cmp x25, #3
 b.eq Lseed
 sub x28, sp, #800
Lseed:
 mov x21, x28
 adr x22, Lreturned
 mov x0, #100
 mov x1, #101
 mov x2, #102
 mov x3, #103
 mov x4, #104
 mov x5, #105
 mov x6, #106
 mov x7, #107
 mov x8, #108
 mov x9, #200
 fmov d0, x9
 mov x9, #201
 fmov d1, x9
 mov x9, #202
 fmov d2, x9
 mov x9, #203
 fmov d3, x9
 mov x9, #204
 fmov d4, x9
 mov x9, #205
 fmov d5, x9
 mov x9, #206
 fmov d6, x9
 mov x9, #207
 fmov d7, x9
 bl _probe
Lreturned:
 cmp x0, #100
 b.ne Lfailed
 cmp x1, #101
 b.ne Lfailed
 cmp x2, #102
 b.ne Lfailed
 cmp x3, #103
 b.ne Lfailed
 cmp x4, #104
 b.ne Lfailed
 cmp x5, #105
 b.ne Lfailed
 cmp x6, #106
 b.ne Lfailed
 cmp x7, #107
 b.ne Lfailed
 cmp x8, #108
 b.ne Lfailed
 fmov x9, d0
 cmp x9, #200
 b.ne Lfailed
 fmov x9, d1
 cmp x9, #201
 b.ne Lfailed
 fmov x9, d2
 cmp x9, #202
 b.ne Lfailed
 fmov x9, d3
 cmp x9, #203
 b.ne Lfailed
 fmov x9, d4
 cmp x9, #204
 b.ne Lfailed
 fmov x9, d5
 cmp x9, #205
 b.ne Lfailed
 fmov x9, d6
 cmp x9, #206
 b.ne Lfailed
 fmov x9, d7
 cmp x9, #207
 b.ne Lfailed
 mov x9, sp
 cmp x9, x19
 b.ne Lfailed
 cmp x29, x20
 b.ne Lfailed
 cmp x30, x22
 b.ne Lfailed
 cmp x28, x21
 b.ne Lfailed
 cbnz x24, Lfailed
 mov x9, #0
 cmp x25, #2
 b.eq Lexpectgrow
 cmp x25, #3
 b.ne Lcheckcount
Lexpectgrow:
 mov x9, #1
Lcheckcount:
 cmp x23, x9
 b.ne Lfailed
 mov x0, #0
 b Ldone
Lfailed:
 mov x0, #1
Ldone:
 ldp x19, x20, [sp]
 ldp x21, x22, [sp, #16]
 ldp x23, x24, [sp, #32]
 ldp x25, x26, [sp, #48]
 ldp x27, x28, [sp, #64]
 ldp x29, x30, [sp, #80]
 add sp, sp, #96
 ret

.globl _meh_morestack
_meh_morestack:
 add x23, x23, #1
 cmp x0, #784
 b.ne Lbadstub
 add x9, sp, #144
 cmp x29, x9
 b.ne Lbadstub
 ldp x9, x10, [x29]
 cmp x9, x20
 b.ne Lbadstub
 cmp x10, x22
 b.eq Lclobber
Lbadstub:
 mov x24, #1
Lclobber:
 mov x0, #-1
 mov x1, #-1
 mov x2, #-1
 mov x3, #-1
 mov x4, #-1
 mov x5, #-1
 mov x6, #-1
 mov x7, #-1
 mov x8, #-1
 mov x9, #-1
 mov x10, #-1
 mov x11, #-1
 mov x12, #-1
 mov x13, #-1
 mov x14, #-1
 mov x15, #-1
 mov x16, #-1
 mov x17, #-1
 fmov d0, x9
 fmov d1, x9
 fmov d2, x9
 fmov d3, x9
 fmov d4, x9
 fmov d5, x9
 fmov d6, x9
 fmov d7, x9
 ret

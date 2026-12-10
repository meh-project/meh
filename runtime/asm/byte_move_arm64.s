// Baseline A64 bounded memmove. Load each complete block before storing it.
.text
.p2align 2
.globl meh_bytes_move
.type meh_bytes_move, %function
meh_bytes_move:
	cmp x2, #0
	b.le .Lmove_done
	cmp x0, x1
	b.eq .Lmove_done
	b.lo .Lmove_forward
	sub x3, x0, x1
	cmp x3, x2
	b.hs .Lmove_forward
	add x0, x0, x2
	add x1, x1, x2
	cmp x2, #64
	b.lo .Lmove_back16
.Lmove_back64:
	ldp x4, x5, [x1, #-64]!
	ldp x6, x7, [x1, #16]
	ldp x8, x9, [x1, #32]
	ldp x10, x11, [x1, #48]
	stp x4, x5, [x0, #-64]!
	stp x6, x7, [x0, #16]
	stp x8, x9, [x0, #32]
	stp x10, x11, [x0, #48]
	sub x2, x2, #64
	cmp x2, #64
	b.hs .Lmove_back64
.Lmove_back16:
	cmp x2, #16
	b.lo .Lmove_back_tail
.Lmove_back16_loop:
	ldp x4, x5, [x1, #-16]!
	stp x4, x5, [x0, #-16]!
	sub x2, x2, #16
	cmp x2, #16
	b.hs .Lmove_back16_loop
.Lmove_back_tail:
	tbz x2, #3, .Lmove_back4
	ldr x4, [x1, #-8]!
	str x4, [x0, #-8]!
.Lmove_back4:
	tbz x2, #2, .Lmove_back2
	ldr w4, [x1, #-4]!
	str w4, [x0, #-4]!
.Lmove_back2:
	tbz x2, #1, .Lmove_back1
	ldrh w4, [x1, #-2]!
	strh w4, [x0, #-2]!
.Lmove_back1:
	tbz x2, #0, .Lmove_done
	ldrb w4, [x1, #-1]
	strb w4, [x0, #-1]
	ret
.Lmove_forward:
	cmp x2, #64
	b.lo .Lmove_fwd16
.Lmove_fwd64:
	ldp x6, x7, [x1, #16]
	ldp x8, x9, [x1, #32]
	ldp x10, x11, [x1, #48]
	ldp x4, x5, [x1], #64
	stp x6, x7, [x0, #16]
	stp x8, x9, [x0, #32]
	stp x10, x11, [x0, #48]
	stp x4, x5, [x0], #64
	sub x2, x2, #64
	cmp x2, #64
	b.hs .Lmove_fwd64
.Lmove_fwd16:
	cmp x2, #16
	b.lo .Lmove_fwd_tail
.Lmove_fwd16_loop:
	ldp x4, x5, [x1], #16
	stp x4, x5, [x0], #16
	sub x2, x2, #16
	cmp x2, #16
	b.hs .Lmove_fwd16_loop
.Lmove_fwd_tail:
	tbz x2, #3, .Lmove_fwd4
	ldr x4, [x1], #8
	str x4, [x0], #8
.Lmove_fwd4:
	tbz x2, #2, .Lmove_fwd2
	ldr w4, [x1], #4
	str w4, [x0], #4
.Lmove_fwd2:
	tbz x2, #1, .Lmove_fwd1
	ldrh w4, [x1], #2
	strh w4, [x0], #2
.Lmove_fwd1:
	tbz x2, #0, .Lmove_done
	ldrb w4, [x1]
	strb w4, [x0]
.Lmove_done:
	ret
.size meh_bytes_move, .-meh_bytes_move
.section .note.GNU-stack,"",%progbits

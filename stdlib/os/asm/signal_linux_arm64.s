// Signal-safe entry: no allocation, scheduler, TLS or libc calls.
// The raw syscall adapter preserves errno. State: fd@0, atomic drops@4.
.text
.hidden meh_signal_state
.hidden meh_signal_handler
.hidden meh_signal_enqueue
.p2align 2
.globl meh_signal_state
meh_signal_state:
	adrp x0, Lsignal_state
	add x0, x0, :lo12:Lsignal_state
	ret
.globl meh_signal_handler
meh_signal_handler:
	adrp x0, meh_signal_enqueue
	add x0, x0, :lo12:meh_signal_enqueue
	ret
.globl meh_signal_enqueue
meh_signal_enqueue:
	.cfi_startproc
	sub sp, sp, #32
	.cfi_def_cfa_offset 32
	str x30, [sp, #24]
	.cfi_offset 30, -8
	strb w0, [sp]
	adrp x9, Lsignal_state
	add x9, x9, :lo12:Lsignal_state
	ldr w1, [x9]
	tbnz w1, #31, 3f
	mov x0, #64
	mov x2, sp
	mov x3, #1
	mov x4, #0
	mov x5, #0
	mov x6, #0
	bl meh_syscall6
	cmn x0, #11
	b.ne 3f
	adrp x9, Lsignal_state
	add x9, x9, :lo12:Lsignal_state
	add x9, x9, #4
	mov w13, #0x7fffffff
1:
	ldxr w10, [x9]
	cmp w10, w13
	b.hs 2f
	add w11, w10, #1
	stxr w12, w11, [x9]
	cbnz w12, 1b
	b 3f
2:
	clrex
3:
	ldr x30, [sp, #24]
	add sp, sp, #32
	.cfi_def_cfa_offset 0
	ret
	.cfi_endproc
.data
.p2align 3
Lsignal_state:
	.long -1
	.long 0
.section .note.GNU-stack,"",@progbits

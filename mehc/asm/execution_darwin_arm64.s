.text
.p2align 2
.globl _mehc_execution_state
_mehc_execution_state:
	adrp x0, Lexecution_state@PAGE
	add x0, x0, Lexecution_state@PAGEOFF
	ret
.globl _mehc_execution_event_address
_mehc_execution_event_address:
	adrp x0, Lexecution_event@PAGE
	add x0, x0, Lexecution_event@PAGEOFF
	ret
Lexecution_event:
	adrp x9, Lexecution_state@PAGE
	add x9, x9, Lexecution_state@PAGEOFF
1:
	ldaxr x10, [x9]
	add x10, x10, #1
	stlxr w11, x10, [x9]
	cbnz w11, 1b
	ret
.globl _mehc_execution_capture_address
_mehc_execution_capture_address:
	adrp x0, Lexecution_capture@PAGE
	add x0, x0, Lexecution_capture@PAGEOFF
	ret
Lexecution_capture:
	adrp x9, Lexecution_state@PAGE
	add x9, x9, Lexecution_state@PAGEOFF
	add x10, x9, #16
	ldar x10, [x10]
	cbz x10, 2f
	stp x28, x30, [sp, #-64]!
	stp x0, x1, [sp, #16]
	bl _pthread_self
	adrp x9, Lexecution_state@PAGE
	add x9, x9, Lexecution_state@PAGEOFF
	ldr x10, [x9, #24]
	cmp x0, x10
	b.ne 1f
	ldr x11, [x9, #8]
	ldp x0, x9, [x11]
	ldr x16, [x9, #8]
	stp x0, x16, [sp, #32]
	mov x28, #0
	bl _mehfn.retain
	ldp x0, x16, [sp, #32]
	ldp x1, x2, [sp, #16]
	blr x16
1:
	ldp x28, x30, [sp], #64
2:
	ret
.globl _mehc_execution_active
_mehc_execution_active:
	adrp x9, Lexecution_state@PAGE
	add x9, x9, Lexecution_state@PAGEOFF
	add x9, x9, #16
	stlr x0, [x9]
	ret
.globl _mehc_execution_signature
_mehc_execution_signature:
	sub sp, sp, #32
	stp x29, x30, [sp, #16]
	add x29, sp, #16
	str x1, [sp] // Darwin variadic argument, after fixed fd and command.
	mov x1, #103 // F_ADDFILESIGS_INFO, query the vnode's cached signature.
	bl _fcntl
	ldp x29, x30, [sp, #16]
	add sp, sp, #32
	ret
.globl _mehc_execution_close
_mehc_execution_close:
	b _close
.globl _mehc_execution_task
_mehc_execution_task:
	adrp x9, _mach_task_self_@GOTPAGE
	ldr x9, [x9, _mach_task_self_@GOTPAGEOFF]
	ldr w0, [x9]
	ret
.globl _mehc_execution_headroom
_mehc_execution_headroom:
	cbz x28, 1f
	mov x9, sp
	subs x0, x9, x28
	b.hs 2f
	mov x0, #0
	ret
1:
	mov x0, #0x1000000
2:
	ret
.globl _mehc_execution_rename
_mehc_execution_rename:
	mov x16, #128 // SYS_rename.
	movk x16, #0x200, lsl #16
	svc #0x80
	b.cc 1f
	neg x0, x0
1:
	ret
.data
.p2align 3
Lexecution_state:
	.quad 0, 0, 0, 0, 0

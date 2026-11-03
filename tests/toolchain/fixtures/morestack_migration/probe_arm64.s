.text
.globl _probe
_probe:
	stp x29, x30, [sp, #-112]!
	stp x19, x20, [sp, #16]
	stp x21, x22, [sp, #32]
	stp x23, x24, [sp, #48]
	stp x25, x26, [sp, #64]
	stp x27, x28, [sp, #80]
	mov x29, sp
	adrp x9, _original_sp@PAGE
	mov x10, sp
	str x10, [x9, _original_sp@PAGEOFF]
	mov x9, #0x3344
	movk x9, #0x1122, lsl #16
	str x9, [sp, #96]
	mov x0, #0x111
	mov x19, #0x111
	mov x20, #0x222
	mov x21, #0x333
	mov x28, #0x888
	bl _meh_morestack
	mov w0, #0
	cmp x19, #0x111
	b.eq 1f
	orr w0, w0, #1
1:
	cmp x20, #0x222
	b.eq 2f
	orr w0, w0, #2
2:
	cmp x21, #0x333
	b.eq 3f
	orr w0, w0, #4
3:
	adrp x9, _expected_sp@PAGE
	ldr x10, [x9, _expected_sp@PAGEOFF]
	mov x11, sp
	cmp x11, x10
	b.eq 4f
	orr w0, w0, #128
4:
	adrp x9, _expected_fp@PAGE
	ldr x10, [x9, _expected_fp@PAGEOFF]
	cmp x29, x10
	b.eq 5f
	orr w0, w0, #256
5:
	ldr x10, [sp, #96]
	mov x9, #0x3344
	movk x9, #0x1122, lsl #16
	cmp x10, x9
	b.eq 6f
	orr w0, w0, #512
6:
	adrp x9, _original_sp@PAGE
	ldr x10, [x9, _original_sp@PAGEOFF]
	mov sp, x10
	ldp x19, x20, [sp, #16]
	ldp x21, x22, [sp, #32]
	ldp x23, x24, [sp, #48]
	ldp x25, x26, [sp, #64]
	ldp x27, x28, [sp, #80]
	ldp x29, x30, [sp], #112
	ret

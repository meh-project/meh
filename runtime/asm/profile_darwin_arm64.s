.text

Lmeh_profile_signal:
	ldr x10, [x2, #48]
	ldr x9, [x10, #272]
	adrp x10, _var.profileEnabled@PAGE
	add x10, x10, _var.profileEnabled@PAGEOFF
	ldr x10, [x10]
	cbz x10, 9f
	adrp x10, _var.profileSamples@PAGE
	add x10, x10, _var.profileSamples@PAGEOFF
	ldr x10, [x10]
	cbz x10, 9f
	adrp x12, _var.profileCount@PAGE
	add x12, x12, _var.profileCount@PAGEOFF
1:
	ldaxr x13, [x12]
	add x14, x13, #1
	stlxr w15, x14, [x12]
	cbnz w15, 1b
	adrp x16, _var.profileCapacity@PAGE
	add x16, x16, _var.profileCapacity@PAGEOFF
	ldr x16, [x16]
	cmp x13, x16
	b.hs 8f
	lsl x13, x13, #3
	add x10, x10, x13
	str x9, [x10]
	b 9f
8:
	b 9f
9:
	ret

.weak_definition _meh_profile_install
.globl _meh_profile_install
_meh_profile_install:
	sub sp, sp, #256
	stp x19, x20, [sp, #224]
	stp x21, x30, [sp, #240]
	mov x19, x0
	add x20, sp, #16
	stp xzr, xzr, [x20]
	stp xzr, xzr, [x20, #16]
	stp xzr, xzr, [x20, #32]
	stp xzr, xzr, [x20, #48]
	stp xzr, xzr, [x20, #64]
	stp xzr, xzr, [x20, #80]
	stp xzr, xzr, [x20, #96]
	stp xzr, xzr, [x20, #112]
	str xzr, [x20, #128]
	adrp x0, Lmeh_profile_signal@PAGE
	add x0, x0, Lmeh_profile_signal@PAGEOFF
	str x0, [x20]
	mov w0, #0x41
	str w0, [x20, #12]
	mov w0, #27
	mov x1, x20
	mov x2, #0
	// Darwin's raw sigaction syscall does not install libc's signal
	// trampoline.  Use libc here so the handler returns through the ABI
	// required by the kernel.
	bl _sigaction
	cbnz w0, 1f
	add x21, sp, #176
	stp xzr, xzr, [x21]
	stp xzr, xzr, [x21, #16]
	mov x0, x19
	mov w1, #0x4240
	movk w1, #0xf, lsl #16
	udiv x2, x0, x1
	msub x3, x2, x1, x0
	stp x2, x3, [x21]
	stp x2, x3, [x21, #16]
	mov w0, #2
	mov x1, x21
	mov x2, #0
	bl _setitimer
	cbnz w0, 1f
	mov x0, #0
	b 2f
1:
	mov x0, #-1
2:
	ldp x19, x20, [sp, #224]
	ldp x21, x30, [sp, #240]
	add sp, sp, #256
	ret

.weak_definition _meh_profile_disable
.globl _meh_profile_disable
_meh_profile_disable:
	sub sp, sp, #48
	stp xzr, xzr, [sp]
	stp xzr, xzr, [sp, #16]
	stp x29, x30, [sp, #32]
	mov w0, #2
	mov x1, sp
	mov x2, #0
	bl _setitimer
	ldp x29, x30, [sp, #32]
	add sp, sp, #48
	ret

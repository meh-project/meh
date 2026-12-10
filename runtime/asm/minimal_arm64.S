	.text
	.align 2

	.global memcpy
	.type memcpy, %function
memcpy:
	mov x3, x0
1:
	cbz x2, 2f
	ldrb w4, [x1], #1
	strb w4, [x0], #1
	subs x2, x2, #1
	b.ne 1b
2:
	mov x0, x3
	ret

	.global memmove
	.type memmove, %function
memmove:
	mov x3, x0
	cmp x0, x1
	b.ls 3f
	add x0, x0, x2
	add x1, x1, x2
1:
	cbz x2, 2f
	ldrb w4, [x1, #-1]!
	strb w4, [x0, #-1]!
	subs x2, x2, #1
	b.ne 1b
	b 2f
3:
	b memcpy
2:
	mov x0, x3
	ret

	.global memset
	.type memset, %function
memset:
	mov x3, x0
1:
	cbz x2, 2f
	strb w1, [x0], #1
	subs x2, x2, #1
	b.ne 1b
2:
	mov x0, x3
	ret

	.global memcmp
	.type memcmp, %function
memcmp:
	cbz x2, 2f
1:
	ldrb w3, [x0], #1
	ldrb w4, [x1], #1
	cmp w3, w4
	b.ne 3f
	subs x2, x2, #1
	b.ne 1b
2:
	mov w0, wzr
	ret
3:
	sub w0, w3, w4
	ret

	.global mehfn.runtimeRawAlloc
	.type mehfn.runtimeRawAlloc, %function
mehfn.runtimeRawAlloc:
	adrp x1, meh_minimal_heap_cursor
	add x1, x1, :lo12:meh_minimal_heap_cursor
	ldr x2, [x1]
	cbnz x2, 1f
	adrp x2, __meh_heap_start
	add x2, x2, :lo12:__meh_heap_start
1:
	adds x0, x0, #15
	b.cs mehfn.runtimeAbort
	and x0, x0, #0xfffffffffffffff0
	adds x3, x2, x0
	b.cs mehfn.runtimeAbort
	adrp x4, __meh_heap_end
	add x4, x4, :lo12:__meh_heap_end
	cmp x3, x4
	b.hi mehfn.runtimeAbort
	str x3, [x1]
	mov x0, x2
	ret

	.global mehfn.runtimeRawFree
	.type mehfn.runtimeRawFree, %function
mehfn.runtimeRawFree:
	ret

	.global mehfn.classAlloc
	.type mehfn.classAlloc, %function
mehfn.classAlloc:
	stp x29, x30, [sp, #-16]!
	mov x29, sp
	bl mehfn.runtimeRawAlloc
	mov w1, #1
	str w1, [x0]
	ldp x29, x30, [sp], #16
	ret

	.global mehfn.retain
	.type mehfn.retain, %function
mehfn.retain:
	cbz x0, 3f
1:
	ldaxr w1, [x0]
	mov w2, #0x7fffffff
	cmp w1, w2
	b.eq 3f
	add w1, w1, #1
	stlxr w2, w1, [x0]
	cbnz w2, 1b
3:
	ret

	.global mehfn.release
	.type mehfn.release, %function
mehfn.release:
	cbz x0, 3f
1:
	ldaxr w2, [x0]
	mov w3, #0x7fffffff
	cmp w2, w3
	b.eq 3f
	subs w2, w2, #1
	stlxr w3, w2, [x0]
	cbnz w3, 1b
	cbnz w2, 3f
	cbz x1, 3f
	stp x29, x30, [sp, #-16]!
	mov x29, sp
	blr x1
	ldp x29, x30, [sp], #16
3:
	ret

	// Minimal diagnostics share the existing fatal halt. Location arguments
	// are accepted by the ABI but require no hosted output facilities.
	.global mehfn.divZero
	.type mehfn.divZero, %function
mehfn.divZero:
	.global mehfn.nilDeref
	.type mehfn.nilDeref, %function
mehfn.nilDeref:
	.global mehfn.runtimeAbort
	.type mehfn.runtimeAbort, %function
mehfn.runtimeAbort:
	brk #0
1:
	wfi
	b 1b

	.global mehfn.strRetain
	.type mehfn.strRetain, %function
mehfn.strRetain:
	ret
	.global mehfn.strRelease
	.type mehfn.strRelease, %function
mehfn.strRelease:
	ret

	.bss
	.align 3
meh_minimal_heap_cursor:
	.xword 0

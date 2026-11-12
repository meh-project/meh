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
	cmp x0, x1
	b.ls memcpy
	mov x3, x0
	add x0, x0, x2
	add x1, x1, x2
1:
	cbz x2, 2f
	ldrb w4, [x1, #-1]!
	strb w4, [x0, #-1]!
	subs x2, x2, #1
	b.ne 1b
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

	.macro meh_basic_fatal name, code
	.global \name
	.type \name, %function
\name:
	brk #\code
1:
	wfe
	b 1b
	.endm

	// BRK immediates are part of Meh's freestanding ABI: abort, overflow,
	// divide-by-zero, nil dereference and bounds failure respectively.
	meh_basic_fatal mehfn.runtimeAbort, 0x4d00
	meh_basic_fatal mehfn.runtimeOverflow, 0x4d01
	.global mehfn.divZero
	.type mehfn.divZero, %function
mehfn.divZero:
	meh_basic_fatal mehfn.runtimeDivideByZero, 0x4d02
	.global mehfn.nilDeref
	.type mehfn.nilDeref, %function
mehfn.nilDeref:
	meh_basic_fatal mehfn.runtimeNil, 0x4d03
	meh_basic_fatal mehfn.runtimeBounds, 0x4d04

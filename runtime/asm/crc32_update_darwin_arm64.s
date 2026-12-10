.text
.p2align 4
.globl _meh_crc32_ieee_update_native
_meh_crc32_ieee_update_native:
	cbz x1, 5f
	cbz x0, 5f
	mov w3, w2
	cmp x1, #3072
	b.lo 2f

	// 3-way parallel CRC32 over 3 x 1024-byte lanes, combined via PMULL.
	// K(2048) = 0x7b4aa8b7, K(1024) = 0xbbf2f6d6 (reflected IEEE shifts).
	movz x9, #0xa8b7
	movk x9, #0x7b4a, lsl #16
	fmov d4, x9
	movz x9, #0xf6d6
	movk x9, #0xbbf2, lsl #16
	fmov d5, x9

0:
	mov w4, #0
	mov w5, #0
	add x6, x0, #1024
	add x7, x0, #2048
	mov x8, #128
1:
	ldp x9, x10, [x0], #16
	ldp x11, x12, [x6], #16
	ldp x13, x14, [x7], #16
	crc32x w3, w3, x9
	crc32x w4, w4, x11
	crc32x w5, w5, x13
	crc32x w3, w3, x10
	crc32x w4, w4, x12
	crc32x w5, w5, x14
	subs x8, x8, #2
	b.ne 1b

	mov w3, w3
	mov w4, w4
	fmov d0, x3
	fmov d1, x4
	pmull v0.1q, v0.1d, v4.1d
	pmull v1.1q, v1.1d, v5.1d
	fmov x9, d0
	fmov x10, d1
	crc32x w3, wzr, x9
	crc32x w4, wzr, x10
	eor w3, w3, w4
	eor w3, w3, w5

	mov x0, x7
	sub x1, x1, #3072
	cmp x1, #3072
	b.hs 0b

2:
	cmp x1, #64
	b.lo 3f
	ldp x9, x10, [x0], #16
	ldp x11, x12, [x0], #16
	crc32x w3, w3, x9
	crc32x w3, w3, x10
	crc32x w3, w3, x11
	crc32x w3, w3, x12
	ldp x9, x10, [x0], #16
	ldp x11, x12, [x0], #16
	crc32x w3, w3, x9
	crc32x w3, w3, x10
	crc32x w3, w3, x11
	crc32x w3, w3, x12
	sub x1, x1, #64
	b 2b

3:
	cmp x1, #8
	b.lo 4f
	ldr x9, [x0], #8
	crc32x w3, w3, x9
	sub x1, x1, #8
	b 3b

4:
	cbz x1, 6f
	ldrb w9, [x0], #1
	crc32b w3, w3, w9
	sub x1, x1, #1
	cbnz x1, 4b

6:
	mov w0, w3
	ret

5:
	mov w0, w2
	ret

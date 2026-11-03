.text
.arch armv8-a+crc
.globl meh_crc32_ieee_update_native
meh_crc32_ieee_update_native:
	cbz x1, 2f
	cbz x0, 2f
	mov w3, w2
1:
	cmp x1, #8
	b.lo 3f
	ldr x4, [x0], #8
	crc32x w3, w3, x4
	sub x1, x1, #8
	b 1b
3:
	cbz x1, 4f
	ldrb w4, [x0], #1
	crc32b w3, w3, w4
	sub x1, x1, #1
	cbnz x1, 3b
4:
	mov w0, w3
	ret
2:
	mov w0, w2
	ret

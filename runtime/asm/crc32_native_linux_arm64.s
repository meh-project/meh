.text
.arch armv8-a+crc
.globl meh_crc32_ieee_native
meh_crc32_ieee_native:
	cbz x1, 2f
	cbz x0, 2f
	mov w2, #-1
1:
	cmp x1, #8
	b.lo 3f
	ldr x3, [x0], #8
	crc32x w2, w2, x3
	sub x1, x1, #8
	b 1b
3:
	cbz x1, 4f
	ldrb w3, [x0], #1
	crc32b w2, w2, w3
	sub x1, x1, #1
	cbnz x1, 3b
4:
	mvn w0, w2
	ret
2:
	mov w0, #0
	ret

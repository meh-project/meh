// ARM64 NEON Adler-32 checksum (baseline ARMv8.0-A, 32 bytes/iter).
.text
.p2align 4
.globl _meh_adler32_neon
_meh_adler32_neon:
	mov x2, #1
	mov x3, #0
	cbz x0, .Ladler_done
	cmp x1, #0
	b.le .Ladler_done

	movz x9, #0xfff1
	cmp x1, #32
	b.lo .Ladler_tail

.Ladler_chunk:
	// 64 blocks * 32 bytes = 2048 bytes max per chunk so v2.8h <= 64*4*255 = 65280.
	lsr x4, x1, #5
	cmp x4, #64
	b.ls .Ladler_chunk_ready
	mov x4, #64
.Ladler_chunk_ready:
	lsl x5, x4, #5

	movi v2.8h, #0
	movi v3.4s, #0
	movi v4.8h, #0
	movi v5.8h, #0
	movi v6.8h, #0
	movi v7.8h, #0

.Ladler_loop32:
	ldp q0, q1, [x0], #32
	uaddw v3.4s, v3.4s, v2.4h
	uaddw2 v3.4s, v3.4s, v2.8h
	uaddw v4.8h, v4.8h, v0.8b
	uaddw2 v5.8h, v5.8h, v0.16b
	uaddw v6.8h, v6.8h, v1.8b
	uaddw2 v7.8h, v7.8h, v1.16b
	add v2.8h, v4.8h, v5.8h
	add v16.8h, v6.8h, v7.8h
	add v2.8h, v2.8h, v16.8h
	subs x4, x4, #1
	b.ne .Ladler_loop32

	// Sum v3.4s -> x8 (sum of prior block sums, weighted by 32).
	addv s3, v3.4s
	umov w8, v3.s[0]

	// Sum v4.8h, v5.8h, v6.8h into 32-bit lanes -> weights 24, 16, 8.
	uxtl v16.4s, v4.4h
	uaddw2 v16.4s, v16.4s, v4.8h
	addv s16, v16.4s
	umov w6, v16.s[0]

	uxtl v17.4s, v5.4h
	uaddw2 v17.4s, v17.4s, v5.8h
	addv s17, v17.4s
	umov w7, v17.s[0]

	uxtl v18.4s, v6.4h
	uaddw2 v18.4s, v18.4s, v6.8h
	addv s18, v18.4s
	umov w10, v18.s[0]

	// b += a * chunkBytes + (sum(v3) << 5) + 24*sum(v4) + 16*sum(v5) + 8*sum(v6)
	madd x3, x2, x5, x3
	add x3, x3, x8, lsl #5
	add x6, x6, x6, lsl #1
	add x3, x3, x6, lsl #3
	add x3, x3, x7, lsl #4
	add x3, x3, x10, lsl #3

	// Compute both sum(v2) (x6) and dot(v2, [8,7,6,5,4,3,2,1]) (x7) via prefix sums.
	umov w6, v2.h[0]
	mov x7, x6
	umov w10, v2.h[1]
	add x6, x6, x10
	add x7, x7, x6
	umov w10, v2.h[2]
	add x6, x6, x10
	add x7, x7, x6
	umov w10, v2.h[3]
	add x6, x6, x10
	add x7, x7, x6
	umov w10, v2.h[4]
	add x6, x6, x10
	add x7, x7, x6
	umov w10, v2.h[5]
	add x6, x6, x10
	add x7, x7, x6
	umov w10, v2.h[6]
	add x6, x6, x10
	add x7, x7, x6
	umov w10, v2.h[7]
	add x6, x6, x10
	add x7, x7, x6

	add x2, x2, x6
	add x3, x3, x7

	udiv x8, x2, x9
	msub x2, x8, x9, x2
	udiv x8, x3, x9
	msub x3, x8, x9, x3

	sub x1, x1, x5
	cmp x1, #32
	b.hs .Ladler_chunk

.Ladler_tail:
	cbz x1, .Ladler_done
.Ladler_tail_loop:
	ldrb w6, [x0], #1
	add x2, x2, x6
	add x3, x3, x2
	subs x1, x1, #1
	b.ne .Ladler_tail_loop

	udiv x8, x2, x9
	msub x2, x8, x9, x2
	udiv x8, x3, x9
	msub x3, x8, x9, x3

.Ladler_done:
	orr x0, x2, x3, lsl #16
	ret

// ARM64 fast DEFLATE Huffman literal/length-distance decode loop.
// Signature:
//   meh_inflate_codes_fast(braddr:uint64, outaddr:uint64, litFast:uint64,
//                          distFast:uint64, litItems:uint64, window:int64,
//                          limit:int64) int64
//
// Returns:
//   0    -> end of block (sym == 256)
//   1    -> fall back to slow path
//  >= 3  -> long distance code (dn == 0) with already-decoded match length
//  -3    -> distance beyond output
//  -4    -> distance beyond window
.text
.p2align 4
.globl _meh_inflate_codes_fast
_meh_inflate_codes_fast:
	stp x19, x20, [sp, #-32]!
	stp x21, x22, [sp, #16]

	mov x19, x0                    // braddr
	mov x20, x1                    // outaddr
	// x2 = litFast, x3 = distFast, x4 = litItems, x5 = window, x6 = limit

	ldr x12, [x20, #8]             // outlen
	ldr x13, [x20, #16]            // outcap
	ldr x21, [x20, #24]            // outitems

	ldr x11, [x19, #32]            // nbits
	ldr x10, [x19, #24]            // acc
	ldr x14, [x19, #16]            // pos
	ldr x15, [x19, #8]             // data slice header
	ldr x22, [x15, #24]            // dataItems
	ldr x15, [x15, #8]             // dataLen

	add x8, x22, x14               // inCur = dataItems + pos
	add x14, x21, x12              // outCur = outitems + outlen

	// Guard minimum headroom: 16 bytes input, 276 bytes output (258 + 16 overrun).
	cmp x15, #16
	b.lt .Lret_fallback_early
	sub x15, x15, #16
	add x9, x22, x15               // inEnd = dataItems + dataLen - 16

	cmp x6, x13
	csel x13, x6, x13, lt          // min(limit, outcap)
	cmp x13, #276
	b.lt .Lret_fallback_early
	sub x13, x13, #276
	add x7, x21, x13               // outEnd = outitems + min(limit, outcap) - 276

	mov x6, x14                    // x6 = outCur

	// Initial refill before loop so nbits >= 56 (guarantees >= 11 valid bits at every .Lloop).
	cmp x8, x9
	b.hi .Lret_fallback
	ldr x12, [x8]
	lsl x12, x12, x11
	orr x10, x10, x12
	eor x13, x11, #63
	add x8, x8, x13, lsr #3
	orr x11, x11, #56

.p2align 4
.Lloop:
	cmp x8, x9
	b.hi .Lret_fallback
	cmp x6, x7
	b.hi .Lret_fallback

	// Issue 11-bit litFast lookup (from already-valid low bits of x10, nbits >= 11)
	// in parallel with the 64-bit input refill load!
	and x14, x10, #0x7ff
	ldr x15, [x8]
	ldr w12, [x2, x14, lsl #2]
	lsl x15, x15, x11
	orr x10, x10, x15
	eor x13, x11, #63
	add x8, x8, x13, lsr #3
	orr x11, x11, #56

.Ldecode1:
	and x13, x12, #0xf             // n
	cbz x13, .Lslow_lit
	lsr x14, x12, #9               // val
	cmp x14, #256
	b.hs .Lnot_lit

	// Literal 1: consume, store, and speculatively decode symbol 2 (nbits >= 45).
	lsr x10, x10, x13
	sub x11, x11, x13
	strb w14, [x6], #1

	and x12, x10, #0x7ff
	ldr w12, [x2, x12, lsl #2]
	and x13, x12, #0xf             // n2
	cbz x13, .Lloop
	lsr x14, x12, #9               // val2
	cmp x14, #256
	b.hs .Llit2_not_lit

	lsr x10, x10, x13
	sub x11, x11, x13
	strb w14, [x6], #1

	// Literal 3 (nbits >= 34; if match, loop back so nbits stays >= 11).
	and x12, x10, #0x7ff
	ldr w12, [x2, x12, lsl #2]
	and x13, x12, #0xf             // n3
	cbz x13, .Lloop
	lsr x14, x12, #9               // val3
	cmp x14, #256
	b.hs .Lloop

	lsr x10, x10, x13
	sub x11, x11, x13
	strb w14, [x6], #1

	// Literal 4 (nbits >= 23; consuming <= 11 leaves nbits >= 12 >= 11 for .Lloop).
	and x12, x10, #0x7ff
	ldr w12, [x2, x12, lsl #2]
	and x13, x12, #0xf             // n4
	cbz x13, .Lloop
	lsr x14, x12, #9               // val4
	cmp x14, #256
	b.hs .Lloop

	lsr x10, x10, x13
	sub x11, x11, x13
	strb w14, [x6], #1
	b .Lloop

.Llit2_not_lit:
	cmp x11, #50
	b.lo .Lloop

.Lnot_lit:
	cmp x14, #256
	b.eq .Lret_eob_consume

	// Single-shift length + extraBits: advance x10 by total = n + extraBits
	// immediately so 10-bit distFast lookup runs in parallel with extra/length math!
	ubfx x15, x12, #4, #5          // total = n + extraBits
	lsr x17, x10, x13              // acc >> n
	lsr x10, x10, x15              // acc >>= total
	sub x11, x11, x15              // nbits -= total

	// Start 10-bit distFast lookup immediately in parallel!
	and x12, x10, #0x3ff
	ldr w12, [x3, x12, lsl #2]

	sub x16, x15, x13              // extraBits = total - n
	mov x13, #-1
	lsl x13, x13, x16
	bic x17, x17, x13              // extra
	sub x14, x14, #257
	add x15, x14, x17              // length

	// Single-shift distance + dextraBits: advance x10 by dtotal immediately!
	and x13, x12, #0xf             // dn
	cbz x13, .Lret_long_dist
	ubfx x16, x12, #4, #5          // dtotal = dn + dextraBits
	lsr x17, x10, x13              // acc >> dn
	lsr x10, x10, x16              // acc >>= dtotal
	sub x11, x11, x16              // nbits -= dtotal
	sub x16, x16, x13              // dextraBits = dtotal - dn
	mov x13, #-1
	lsl x13, x13, x16
	bic x17, x17, x13              // de
	add x14, x17, x12, lsr #9      // distance

	// Validate distance against output length and window.
	sub x12, x6, x21
	cmp x14, x12
	b.hi .Lret_beyond_out
	cmp x14, x5
	b.hi .Lret_beyond_win

	// Pipeline next litFast lookup (nbits >= 11 already) AND next 64-bit input
	// refill in parallel with the match copy! w0 holds the preloaded litFast entry.
	and x0, x10, #0x7ff
	ldr x17, [x8]
	ldr w0, [x2, x0, lsl #2]
	sub x16, x6, x14               // src = outCur - distance
	lsl x17, x17, x11
	orr x10, x10, x17
	eor x13, x11, #63
	add x8, x8, x13, lsr #3
	orr x11, x11, #56

	cmp x14, #16
	b.lo .Lcopy_short_dist

	// Fast non-overlapping 16-byte NEON match copy.
	ldr q0, [x16]
	str q0, [x6]
	cmp x15, #16
	b.ls .Lmatch_done
	mov x12, #16
.Lcopy16_loop:
	ldr q0, [x16, x12]
	str q0, [x6, x12]
	add x12, x12, #16
	cmp x12, x15
	b.lo .Lcopy16_loop

.Lmatch_done:
	add x6, x6, x15
	cmp x8, x9
	b.hi .Lret_fallback
	cmp x6, x7
	b.hi .Lret_fallback
	mov w12, w0
	b .Ldecode1

.Lcopy_short_dist:
	cmp x14, #8
	b.lo .Lcopy_tiny_dist
	// 8 <= distance < 16: sequential 8-byte loads/stores handle overlap safely.
	ldr x12, [x16]
	str x12, [x6]
	ldr x12, [x16, #8]
	str x12, [x6, #8]
	cmp x15, #16
	b.ls .Lmatch_done
	mov x12, #16
.Lcopy8_loop:
	ldr x13, [x16, x12]
	str x13, [x6, x12]
	add x12, x12, #8
	cmp x12, x15
	b.lo .Lcopy8_loop
	b .Lmatch_done

.Lcopy_tiny_dist:
	// 1 <= distance <= 7: branchless NEON tbl broadcast + 16-byte store loop.
	sub x13, x14, #1
	adr x12, .Ltbl_masks
	ldr d0, [x16]
	add x12, x12, x13, lsl #4
	ldr q1, [x12]
	tbl v0.16b, {v0.16b}, v1.16b
	str q0, [x6]
	cmp x15, #16
	b.ls .Lmatch_done
	adr x12, .Ltbl_steps
	ldrb w13, [x12, x13]
	mov x12, x13
.Lcopy_tbl_loop:
	str q0, [x6, x12]
	add x12, x12, x13
	cmp x12, x15
	b.lo .Lcopy_tbl_loop
	b .Lmatch_done

.Lslow_lit:
	cbz x4, .Lret_fallback
	and x12, x10, #0x1ff
	ldrh w13, [x4, x12, lsl #1]    // root
	cbz w13, .Lret_fallback
	tst x13, #0xf
	b.ne .Lret_fallback
	lsr x13, x13, #4
	sub x13, x13, #1
	add x12, x4, #1024
	ldr w13, [x12, x13, lsl #2]    // desc
	and x14, x13, #0xf             // width
	lsr x15, x10, #9
	mov x17, #-1
	lsl x17, x17, x14
	bic x15, x15, x17              // subIndex
	lsr x13, x13, #4
	add x12, x4, x13
	ldr w13, [x12, x15, lsl #2]    // sub
	and x14, x13, #0xf             // sn
	cbz x14, .Lret_fallback
	lsr x15, x13, #4
	sub x15, x15, #1               // ssym
	cmp x15, #256
	b.hs .Lret_fallback
	lsr x10, x10, x14
	sub x11, x11, x14
	strb w15, [x6], #1
	b .Lloop

.Lret_eob_consume:
	lsr x10, x10, x13
	sub x11, x11, x13
	mov x0, #0
	b .Lepilogue
.Lret_long_dist:
	mov x0, x15
	b .Lepilogue
.Lret_beyond_out:
	mov x0, #-3
	b .Lepilogue
.Lret_beyond_win:
	mov x0, #-4
	b .Lepilogue
.Lret_fallback:
	mov x0, #1
.Lepilogue:
	sub x12, x8, x22
	str x12, [x19, #16]
	str x10, [x19, #24]
	str x11, [x19, #32]
	sub x12, x6, x21
	str x12, [x20, #8]
	ldp x21, x22, [sp, #16]
	ldp x19, x20, [sp], #32
	ret

.Lret_fallback_early:
	mov x0, #1
	ldp x21, x22, [sp, #16]
	ldp x19, x20, [sp], #32
	ret

.p2align 4
.Ltbl_masks:
	.byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
	.byte 0, 1, 0, 1, 0, 1, 0, 1, 0, 1, 0, 1, 0, 1, 0, 1
	.byte 0, 1, 2, 0, 1, 2, 0, 1, 2, 0, 1, 2, 0, 1, 2, 0
	.byte 0, 1, 2, 3, 0, 1, 2, 3, 0, 1, 2, 3, 0, 1, 2, 3
	.byte 0, 1, 2, 3, 4, 0, 1, 2, 3, 4, 0, 1, 2, 3, 4, 0
	.byte 0, 1, 2, 3, 4, 5, 0, 1, 2, 3, 4, 5, 0, 1, 2, 3
	.byte 0, 1, 2, 3, 4, 5, 6, 0, 1, 2, 3, 4, 5, 6, 0, 1
.Ltbl_steps:
	.byte 16, 16, 15, 16, 15, 12, 14, 0

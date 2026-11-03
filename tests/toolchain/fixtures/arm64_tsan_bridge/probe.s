.text
.globl _run_bridge_case
_run_bridge_case:
	// Preserve the C caller's callee-saved state before seeding both banks.
	sub sp, sp, #224
	stp x19, x20, [sp, #0]
	stp x21, x22, [sp, #16]
	stp x23, x24, [sp, #32]
	stp x25, x26, [sp, #48]
	stp x27, x28, [sp, #64]
	stp x29, x30, [sp, #80]
	stp q8, q9, [sp, #96]
	stp q10, q11, [sp, #128]
	stp q12, q13, [sp, #160]
	stp q14, q15, [sp, #192]
	add x29, sp, #80
	mov x19, sp
	mov x20, x0
	mov x21, x1
	mov x24, x2
	mov x9, #200
	fmov d0, x9
	mov x9, #201
	ins v0.d[1], x9
	mov x9, #202
	fmov d1, x9
	mov x9, #203
	ins v1.d[1], x9
	mov x9, #204
	fmov d2, x9
	mov x9, #205
	ins v2.d[1], x9
	mov x9, #206
	fmov d3, x9
	mov x9, #207
	ins v3.d[1], x9
	mov x9, #208
	fmov d4, x9
	mov x9, #209
	ins v4.d[1], x9
	mov x9, #210
	fmov d5, x9
	mov x9, #211
	ins v5.d[1], x9
	mov x9, #212
	fmov d6, x9
	mov x9, #213
	ins v6.d[1], x9
	mov x9, #214
	fmov d7, x9
	mov x9, #215
	ins v7.d[1], x9
	mov x9, #216
	fmov d8, x9
	mov x9, #217
	ins v8.d[1], x9
	mov x9, #218
	fmov d9, x9
	mov x9, #219
	ins v9.d[1], x9
	mov x9, #220
	fmov d10, x9
	mov x9, #221
	ins v10.d[1], x9
	mov x9, #222
	fmov d11, x9
	mov x9, #223
	ins v11.d[1], x9
	mov x9, #224
	fmov d12, x9
	mov x9, #225
	ins v12.d[1], x9
	mov x9, #226
	fmov d13, x9
	mov x9, #227
	ins v13.d[1], x9
	mov x9, #228
	fmov d14, x9
	mov x9, #229
	ins v14.d[1], x9
	mov x9, #230
	fmov d15, x9
	mov x9, #231
	ins v15.d[1], x9
	mov x9, #232
	fmov d16, x9
	mov x9, #233
	ins v16.d[1], x9
	mov x9, #234
	fmov d17, x9
	mov x9, #235
	ins v17.d[1], x9
	mov x9, #236
	fmov d18, x9
	mov x9, #237
	ins v18.d[1], x9
	mov x9, #238
	fmov d19, x9
	mov x9, #239
	ins v19.d[1], x9
	mov x9, #240
	fmov d20, x9
	mov x9, #241
	ins v20.d[1], x9
	mov x9, #242
	fmov d21, x9
	mov x9, #243
	ins v21.d[1], x9
	mov x9, #244
	fmov d22, x9
	mov x9, #245
	ins v22.d[1], x9
	mov x9, #246
	fmov d23, x9
	mov x9, #247
	ins v23.d[1], x9
	mov x9, #248
	fmov d24, x9
	mov x9, #249
	ins v24.d[1], x9
	mov x9, #250
	fmov d25, x9
	mov x9, #251
	ins v25.d[1], x9
	mov x9, #252
	fmov d26, x9
	mov x9, #253
	ins v26.d[1], x9
	mov x9, #254
	fmov d27, x9
	mov x9, #255
	ins v27.d[1], x9
	mov x9, #256
	fmov d28, x9
	mov x9, #257
	ins v28.d[1], x9
	mov x9, #258
	fmov d29, x9
	mov x9, #259
	ins v29.d[1], x9
	mov x9, #260
	fmov d30, x9
	mov x9, #261
	ins v30.d[1], x9
	mov x9, #262
	fmov d31, x9
	mov x9, #263
	ins v31.d[1], x9
	mov x0, #100
	mov x1, #101
	mov x2, #102
	mov x3, #103
	mov x4, #104
	mov x5, #105
	mov x6, #106
	mov x7, #107
	mov x8, #108
	mov x9, #109
	mov x10, #110
	mov x11, #111
	mov x12, #112
	mov x13, #113
	mov x14, #114
	mov x15, #115
	mov x16, #116
	mov x17, #117
	msr nzcv, x21
	blr x20
.globl _bridge_probe_return
_bridge_probe_return:
	stp x0, x1, [x24, #0]
	stp x2, x3, [x24, #16]
	stp x4, x5, [x24, #32]
	stp x6, x7, [x24, #48]
	stp x8, x9, [x24, #64]
	stp x10, x11, [x24, #80]
	stp x12, x13, [x24, #96]
	stp x14, x15, [x24, #112]
	stp x16, x17, [x24, #128]
	mrs x9, nzcv
	str x9, [x24, #656]
	mov x9, sp
	str x9, [x24, #664]
	str q0, [x24, #144]
	str q1, [x24, #160]
	str q2, [x24, #176]
	str q3, [x24, #192]
	str q4, [x24, #208]
	str q5, [x24, #224]
	str q6, [x24, #240]
	str q7, [x24, #256]
	str q8, [x24, #272]
	str q9, [x24, #288]
	str q10, [x24, #304]
	str q11, [x24, #320]
	str q12, [x24, #336]
	str q13, [x24, #352]
	str q14, [x24, #368]
	str q15, [x24, #384]
	str q16, [x24, #400]
	str q17, [x24, #416]
	str q18, [x24, #432]
	str q19, [x24, #448]
	str q20, [x24, #464]
	str q21, [x24, #480]
	str q22, [x24, #496]
	str q23, [x24, #512]
	str q24, [x24, #528]
	str q25, [x24, #544]
	str q26, [x24, #560]
	str q27, [x24, #576]
	str q28, [x24, #592]
	str q29, [x24, #608]
	str q30, [x24, #624]
	str q31, [x24, #640]
	mov sp, x19
	ldp q8, q9, [sp, #96]
	ldp q10, q11, [sp, #128]
	ldp q12, q13, [sp, #160]
	ldp q14, q15, [sp, #192]
	ldp x19, x20, [sp, #0]
	ldp x21, x22, [sp, #16]
	ldp x23, x24, [sp, #32]
	ldp x25, x26, [sp, #48]
	ldp x27, x28, [sp, #64]
	ldp x29, x30, [sp, #80]
	add sp, sp, #224
	ret

// Mock sanitizer callbacks observe arguments, then destroy all caller banks.
.globl ___tsan_read1_pc
___tsan_read1_pc:
	b Lbridge_callback
.globl ___tsan_write1_pc
___tsan_write1_pc:
	b Lbridge_callback
.globl ___tsan_read2_pc
___tsan_read2_pc:
	b Lbridge_callback
.globl ___tsan_write2_pc
___tsan_write2_pc:
	b Lbridge_callback
.globl ___tsan_read4_pc
___tsan_read4_pc:
	b Lbridge_callback
.globl ___tsan_write4_pc
___tsan_write4_pc:
	b Lbridge_callback
.globl ___tsan_read8_pc
___tsan_read8_pc:
	b Lbridge_callback
.globl ___tsan_write8_pc
___tsan_write8_pc:
	b Lbridge_callback
.globl ___tsan_read16_pc
___tsan_read16_pc:
	b Lbridge_callback
.globl ___tsan_write16_pc
___tsan_write16_pc:
	b Lbridge_callback
.globl ___tsan_func_entry
___tsan_func_entry:
	b Lbridge_callback
.globl ___tsan_func_exit
___tsan_func_exit:
	b Lbridge_callback
Lbridge_callback:
	str x0, [x24, #672]
	str x1, [x24, #680]
	mov x9, sp
	str x9, [x24, #688]
	ldr x9, [x24, #696]
	add x9, x9, #1
	str x9, [x24, #696]
	mov x0, #-1
	mov x1, #-1
	mov x2, #-1
	mov x3, #-1
	mov x4, #-1
	mov x5, #-1
	mov x6, #-1
	mov x7, #-1
	mov x8, #-1
	mov x9, #-1
	mov x10, #-1
	mov x11, #-1
	mov x12, #-1
	mov x13, #-1
	mov x14, #-1
	mov x15, #-1
	mov x16, #-1
	mov x17, #-1
	movi v0.16b, #255
	movi v1.16b, #255
	movi v2.16b, #255
	movi v3.16b, #255
	movi v4.16b, #255
	movi v5.16b, #255
	movi v6.16b, #255
	movi v7.16b, #255
	movi v8.16b, #255
	movi v9.16b, #255
	movi v10.16b, #255
	movi v11.16b, #255
	movi v12.16b, #255
	movi v13.16b, #255
	movi v14.16b, #255
	movi v15.16b, #255
	movi v16.16b, #255
	movi v17.16b, #255
	movi v18.16b, #255
	movi v19.16b, #255
	movi v20.16b, #255
	movi v21.16b, #255
	movi v22.16b, #255
	movi v23.16b, #255
	movi v24.16b, #255
	movi v25.16b, #255
	movi v26.16b, #255
	movi v27.16b, #255
	movi v28.16b, #255
	movi v29.16b, #255
	movi v30.16b, #255
	movi v31.16b, #255
	msr nzcv, xzr
	ret

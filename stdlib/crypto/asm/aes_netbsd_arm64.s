// Hardware-only primitives; callers check AES and polynomial-multiply support.
.arch armv8-a+crypto
.text
.p2align 2
.globl meh_aes_subbyte
.hidden meh_aes_subbyte
meh_aes_subbyte:
	dup v0.16b, w0
	movi v1.16b, #0
	aese v0.16b, v1.16b
	umov w0, v0.b[0]
	ret
.globl meh_aes_encrypt
.hidden meh_aes_encrypt
meh_aes_encrypt:
	ldr q0, [x2]
	sub x1, x1, #1
1:
	ldr q1, [x0], #16
	aese v0.16b, v1.16b
	aesmc v0.16b, v0.16b
	subs x1, x1, #1
	b.ne 1b
	ldr q1, [x0], #16
	aese v0.16b, v1.16b
	ldr q1, [x0]
	eor v0.16b, v0.16b, v1.16b
	str q0, [x3]
	ret
.globl meh_aes_product
.hidden meh_aes_product
meh_aes_product:
	fmov d0, x0
	fmov d1, x1
	pmull v0.1q, v0.1d, v1.1d
	str q0, [x2]
	ret
.section .note.GNU-stack,"",@progbits

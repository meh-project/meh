.text
.globl _main
.p2align 2
_main:
	stp x29, x30, [sp, #-48]!
	mov x29, sp
	stp x19, x20, [sp, #16]
	mov x19, x1
	ldr x8, [x19, #8]
	ldrb w8, [x8]
	cmp w8, #'e'
	b.eq Lexec
	cmp w8, #'s'
	b.eq Lspawn
	bl _fork
	cbz w0, Lexec
	tbnz w0, #31, Lerror
	b Lwait
Lspawn:
	bl __NSGetEnviron
	ldr x5, [x0]
	add x0, sp, #32
	ldr x1, [x19, #16]
	mov x2, #0
	mov x3, #0
	add x4, x19, #16
	bl _posix_spawn
	cbnz w0, Lerror
	ldr w0, [sp, #32]
Lwait:
	add x1, sp, #36
	mov x2, #0
	bl _waitpid
	tbnz w0, #31, Lerror
	ldr w0, [sp, #36]
	ubfx w0, w0, #8, #8
	b Lreturn
Lexec:
	ldr x0, [x19, #16]
	add x1, x19, #16
	bl _execv
Lerror:
	mov w0, #127
Lreturn:
	ldp x19, x20, [sp, #16]
	ldp x29, x30, [sp], #48
	ret

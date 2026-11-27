.text
.globl child_arguments
child_arguments:
	leaq arguments(%rip), %rax
	retq
.section .rdata,"dr"
.p2align 3
arguments:
	.quad name, empty, trailing, quotes, unicode
name:
	.byte 90,0,58,0,92,0,116,0,111,0,111,0,108,0,32,0,234,150,46,0,101,0,120,0,101,0,0,0
empty:
	.byte 0,0
trailing:
	.byte 97,0,32,0,98,0,9,0,92,0,92,0,0,0
quotes:
	.byte 98,0,92,0,92,0,34,0,99,0,34,0,0,0
unicode:
	.byte 92,0,62,216,234,221,0,0

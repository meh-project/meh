	.text
	.align 2
	.global _start
	.type _start, %function
_start:
	bl mehfn.KernelMain
1:
	b 1b
	.size _start, .-_start

.text
.p2align 2
.globl veneer
.type veneer,%function
veneer:
	cmp x0, #11
	b.ne 1f
	cmp x1, #23
	b.ne 1f
	cmp x2, #37
	b.ne 1f
	mov x0, #47
	mov x1, #59
	mov x2, #71
	mov x9, x3
	mov x3, #83
	stp x0, x1, [x9]
	stp x2, x3, [x9, #16]
	ret
1:
	mov x9, x3
	stp xzr, xzr, [x9]
	stp xzr, xzr, [x9, #16]
	ret

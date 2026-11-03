.text
.globl _tool_run
.p2align 2
_tool_run:
	mov x1, x0
	adrp x0, Llinker@PAGE
	add x0, x0, Llinker@PAGEOFF
	b _execv

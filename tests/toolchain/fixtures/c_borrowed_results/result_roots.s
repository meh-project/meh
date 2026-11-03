.text
.p2align 2
.globl _MehAuditCResultRoot
_MehAuditCResultRoot:
	adrp x9, LMehAuditCResultText@PAGE
	add x9, x9, LMehAuditCResultText@PAGEOFF
	mov x10, #7
	stp x9, x10, [x1]
	ret
.section __TEXT,__cstring,cstring_literals
LMehAuditCResultText:
	.asciz "C result-root copy"

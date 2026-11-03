.text
.p2align 2
.globl _MehAuditBorrowedCPair
_MehAuditBorrowedCPair:
	stp x0, xzr, [x1]
	ret
.p2align 2
.globl _MehAuditBorrowedCMixed
_MehAuditBorrowedCMixed:
	stp x0, x1, [x2]
	str xzr, [x2, #16]
	ret
.p2align 2
.globl _MehAuditBorrowedCDerived
_MehAuditBorrowedCDerived:
	mov x9, #7
	stp x0, x9, [x1]
	ret
.p2align 2
.globl _MehAuditCRaw
.globl _MehAuditCRawView
.globl _MehAuditCClass
.globl _MehAuditCList
.globl _MehAuditCMap
.globl _MehAuditCAny
.globl _MehAuditCView
.globl _MehAuditCString
.globl _MehAuditCDerivedScalar
.globl _MehAuditCTwo
.globl _MehAuditCTextTwo
.globl _MehAuditCRecordTwo
.globl _MehAuditCPackedRecordTwo
.globl _MehAuditCViewTwo
.globl _MehAuditCMany
_MehAuditCRaw:
_MehAuditCRawView:
_MehAuditCClass:
_MehAuditCList:
_MehAuditCMap:
_MehAuditCAny:
_MehAuditCView:
_MehAuditCString:
_MehAuditCDerivedScalar:
_MehAuditCTwo:
_MehAuditCTextTwo:
_MehAuditCRecordTwo:
_MehAuditCPackedRecordTwo:
_MehAuditCViewTwo:
_MehAuditCMany:
	ret
.p2align 2
.globl _MehAuditCRawPair
.globl _MehAuditCDerivedPair
_MehAuditCRawPair:
_MehAuditCDerivedPair:
	mov x9, #7
	stp x0, x9, [x1]
	ret
.p2align 2
.globl _MehAuditCErrorByte
.globl _MehAuditCTextByte
_MehAuditCErrorByte:
_MehAuditCTextByte:
	cbz x0, 1f
	ldrb w0, [x0]
	ret
1:
	ret

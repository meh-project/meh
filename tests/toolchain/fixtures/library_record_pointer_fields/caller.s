.text
.p2align 2
// A three-pointer C record is indirect in x0; its return storage is x8.
.globl _MehAuditCRecordInspect
_MehAuditCRecordInspect:
	ldr x9, [x0]
	ldr x10, [x0, #8]
	ldr x11, [x0, #16]
	cbz x9, 1f
	cbz x10, 1f
	cbz x11, 1f
	b _recordptr.Inspect
1:
	mov x0, #-1
	ret
.globl _MehAuditCRecordEcho
_MehAuditCRecordEcho:
	b _recordptr.Echo
// One pointer is passed/returned directly in x0, two words in x0/x1.
.globl _MehAuditCSmallInspect
_MehAuditCSmallInspect:
	b _recordptr.SmallInspect
.globl _MehAuditCSmallEcho
_MehAuditCSmallEcho:
	b _recordptr.SmallEcho
.globl _MehAuditCNestedEcho
_MehAuditCNestedEcho:
	b _recordptr.NestedEcho
// Four opaque pointers use indirect by-value argument and result storage.
.globl _MehAuditCOpaqueEcho
_MehAuditCOpaqueEcho:
	b _recordptr.OpaqueEcho

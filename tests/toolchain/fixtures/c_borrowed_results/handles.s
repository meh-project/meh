.text
.p2align 2
.globl _MehAuditCObserveChannel
.globl _MehAuditCAliasChannel
.globl _MehAuditCObserveMutex
.globl _MehAuditCAliasMutex
.globl _MehAuditCObserveGroup
.globl _MehAuditCAliasGroup
.globl _MehAuditCObserveBuffer
.globl _MehAuditCAliasBuffer
_MehAuditCObserveChannel:
_MehAuditCAliasChannel:
_MehAuditCObserveMutex:
_MehAuditCAliasMutex:
_MehAuditCObserveGroup:
_MehAuditCAliasGroup:
_MehAuditCObserveBuffer:
_MehAuditCAliasBuffer:
	ret
.p2align 2
.globl _MehAuditCNewChannel
_MehAuditCNewChannel:
	stp x29, x30, [sp, #-16]!
	mov x29, sp
	bl _mehfn.handles.FixtureChannel
	ldp x29, x30, [sp], #16
	ret
.p2align 2
.globl _MehAuditCNewMutex
_MehAuditCNewMutex:
	stp x29, x30, [sp, #-16]!
	mov x29, sp
	bl _mehfn.handles.FixtureMutex
	ldp x29, x30, [sp], #16
	ret
.p2align 2
.globl _MehAuditCNewGroup
_MehAuditCNewGroup:
	stp x29, x30, [sp, #-16]!
	mov x29, sp
	bl _mehfn.handles.FixtureGroup
	ldp x29, x30, [sp], #16
	ret
.p2align 2
.globl _MehAuditCNewBuffer
_MehAuditCNewBuffer:
	stp x29, x30, [sp, #-16]!
	mov x29, sp
	bl _mehfn.handles.FixtureBuffer
	ldp x29, x30, [sp], #16
	ret

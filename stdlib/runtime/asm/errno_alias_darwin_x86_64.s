.text
.globl _meh_runtime_errno
// LLD cannot alias a dylib symbol; preserve the ABI with a tail call.
_meh_runtime_errno:
	jmp ___error

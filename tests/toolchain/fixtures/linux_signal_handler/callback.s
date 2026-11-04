.text
.globl mehfn.coroStackGrowthSignal
.type mehfn.coroStackGrowthSignal,@function
mehfn.coroStackGrowthSignal:
	// A SysV bool result is in AL; upper return-register bits are unspecified.
	movl handler_result(%rip), %eax
	ret
.size mehfn.coroStackGrowthSignal, .-mehfn.coroStackGrowthSignal
.section .note.GNU-stack,"",@progbits

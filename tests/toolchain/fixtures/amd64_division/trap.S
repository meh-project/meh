.text
.global mehfn.divZero
.type mehfn.divZero,@function
mehfn.divZero:
	mov $86,%edi
	mov $231,%eax
	syscall
	ud2
.size mehfn.divZero,.-mehfn.divZero
.section .note.GNU-stack,"",@progbits

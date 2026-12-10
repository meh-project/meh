.text
.globl meh_syscall6
.type meh_syscall6,@function
meh_syscall6:
	jmp mehfn.openbsdHostedSyscall
.size meh_syscall6, .-meh_syscall6

.globl meh_openbsd_select
.type meh_openbsd_select,@function
meh_openbsd_select:
	jmp select@PLT
.size meh_openbsd_select, .-meh_openbsd_select

.globl meh_openbsd_close
.type meh_openbsd_close,@function
meh_openbsd_close:
	jmp close@PLT
.size meh_openbsd_close, .-meh_openbsd_close

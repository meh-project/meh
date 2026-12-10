.text
.globl meh_syscall6
.type meh_syscall6,%function
meh_syscall6:
	b mehfn.openbsdHostedSyscall
.size meh_syscall6, .-meh_syscall6

.globl meh_openbsd_select
.type meh_openbsd_select,%function
meh_openbsd_select:
	b select
.size meh_openbsd_select, .-meh_openbsd_select

.globl meh_openbsd_close
.type meh_openbsd_close,%function
meh_openbsd_close:
	b close
.size meh_openbsd_close, .-meh_openbsd_close

.section __DATA,__bss
.p2align 2
_meh_scheduler_mutex:
	.space 4
_meh_scheduler_condition:
	.space 4

.text
.p2align 2
.globl _meh_sched_lock
_meh_sched_lock:
	adrp x0, _meh_scheduler_mutex@PAGE
	add x0, x0, _meh_scheduler_mutex@PAGEOFF
	b _meh_stage2_mutex_lock

.globl _meh_sched_unlock
_meh_sched_unlock:
	adrp x0, _meh_scheduler_mutex@PAGE
	add x0, x0, _meh_scheduler_mutex@PAGEOFF
	b _meh_stage2_mutex_unlock

.globl _meh_sched_signal
_meh_sched_signal:
	adrp x0, _meh_scheduler_condition@PAGE
	add x0, x0, _meh_scheduler_condition@PAGEOFF
	b _meh_stage2_cond_signal

.globl _meh_sched_broadcast
_meh_sched_broadcast:
	adrp x0, _meh_scheduler_condition@PAGE
	add x0, x0, _meh_scheduler_condition@PAGEOFF
	b _meh_stage2_cond_broadcast

.globl _meh_sched_cond_wait
_meh_sched_cond_wait:
	adrp x0, _meh_scheduler_condition@PAGE
	add x0, x0, _meh_scheduler_condition@PAGEOFF
	adrp x1, _meh_scheduler_mutex@PAGE
	add x1, x1, _meh_scheduler_mutex@PAGEOFF
	b _meh_stage2_cond_wait

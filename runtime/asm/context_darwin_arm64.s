.tbss _meh_tls_state$tlv$init, 32, 3
.section __DATA,__thread_vars,thread_local_variables
_meh_tls_state:
	.quad __tlv_bootstrap
	.quad 0
	.quad _meh_tls_state$tlv$init
.data
.p2align 3
_meh_tls_fast_state:
	.space 32
_meh_tls_multiworker_flag:
	.quad 0
.text
.subsections_via_symbols
.globl _meh_frame_base
_meh_frame_base:
	mov x0, sp
	ret
.p2align 2
.globl _exit
_exit:
	mov w16, #1
	movk w16, #0x200, lsl #16
	svc #0x80
1:
	b 1b
.globl _strlen
_strlen:
	mov x1, x0
1:
	ldrb w2, [x1], #1
	cbnz w2, 1b
	sub x0, x1, x0
	sub x0, x0, #1
	ret
.globl _bzero
_bzero:
	mov x2, x0
	mov x3, x1
	// Clear whole pairs without crossing the requested range, even when
	// the destination is unaligned or ends at a protected page boundary.
1:
	cmp x3, #16
	b.lo 2f
	stp xzr, xzr, [x2], #16
	sub x3, x3, #16
	b 1b
2:
	cbz x3, 4f
3:
	strb wzr, [x2], #1
	subs x3, x3, #1
	b.ne 3b
4:
	ret
.globl _meh_tls_worker_get
_meh_tls_worker_get:
	adrp x9, _meh_tls_multiworker_flag@PAGE
	ldr x9, [x9, _meh_tls_multiworker_flag@PAGEOFF]
	cbnz x9, 1f
	adrp x9, _meh_tls_fast_state@PAGE
	ldr x0, [x9, _meh_tls_fast_state@PAGEOFF]
	ret
1:
	stp x29, x30, [sp, #-16]!
	adrp x0, _meh_tls_state@TLVPPAGE
	ldr x0, [x0, _meh_tls_state@TLVPPAGEOFF]
	ldr x9, [x0]
	blr x9
	ldr x0, [x0]
	ldp x29, x30, [sp], #16
	ret
.globl _meh_tls_worker_set
_meh_tls_worker_set:
	adrp x9, _meh_tls_multiworker_flag@PAGE
	ldr x9, [x9, _meh_tls_multiworker_flag@PAGEOFF]
	cbnz x9, 1f
	adrp x9, _meh_tls_fast_state@PAGE
	str x0, [x9, _meh_tls_fast_state@PAGEOFF]
	ret
1:
	sub sp, sp, #32
	stp x29, x30, [sp, #16]
	str x19, [sp, #8]
	mov x19, x0
	adrp x0, _meh_tls_state@TLVPPAGE
	ldr x0, [x0, _meh_tls_state@TLVPPAGEOFF]
	ldr x9, [x0]
	blr x9
	str x19, [x0]
	ldr x19, [sp, #8]
	ldp x29, x30, [sp, #16]
	add sp, sp, #32
	ret
.globl _meh_tls_coro_get
_meh_tls_coro_get:
	adrp x9, _meh_tls_multiworker_flag@PAGE
	ldr x9, [x9, _meh_tls_multiworker_flag@PAGEOFF]
	cbnz x9, 1f
	adrp x9, _meh_tls_fast_state@PAGE
	add x9, x9, _meh_tls_fast_state@PAGEOFF
	ldr x0, [x9, #8]
	ret
1:
	stp x29, x30, [sp, #-16]!
	adrp x0, _meh_tls_state@TLVPPAGE
	ldr x0, [x0, _meh_tls_state@TLVPPAGEOFF]
	ldr x9, [x0]
	blr x9
	ldr x0, [x0, #8]
	ldp x29, x30, [sp], #16
	ret
.globl _meh_tls_coro_set
_meh_tls_coro_set:
	adrp x9, _meh_tls_multiworker_flag@PAGE
	ldr x9, [x9, _meh_tls_multiworker_flag@PAGEOFF]
	cbnz x9, 1f
	adrp x9, _meh_tls_fast_state@PAGE
	add x9, x9, _meh_tls_fast_state@PAGEOFF
	str x0, [x9, #8]
	ret
1:
	sub sp, sp, #32
	stp x29, x30, [sp, #16]
	str x19, [sp, #8]
	mov x19, x0
	adrp x0, _meh_tls_state@TLVPPAGE
	ldr x0, [x0, _meh_tls_state@TLVPPAGEOFF]
	ldr x9, [x0]
	blr x9
	str x19, [x0, #8]
	ldr x19, [sp, #8]
	ldp x29, x30, [sp, #16]
	add sp, sp, #32
	ret
.globl _meh_tls_stack_limit_get
_meh_tls_stack_limit_get:
	mov x0, x28
	ret
.globl _meh_stack_limit
_meh_stack_limit:
	b _meh_tls_stack_limit_get
.globl _meh_tls_stack_limit_set
_meh_tls_stack_limit_set:
	mov x28, x0
	ret
.globl _meh_tls_alt_stack_get
_meh_tls_alt_stack_get:
	adrp x9, _meh_tls_multiworker_flag@PAGE
	ldr x9, [x9, _meh_tls_multiworker_flag@PAGEOFF]
	cbnz x9, 1f
	adrp x9, _meh_tls_fast_state@PAGE
	add x9, x9, _meh_tls_fast_state@PAGEOFF
	ldr x0, [x9, #24]
	ret
1:
	stp x29, x30, [sp, #-16]!
	adrp x0, _meh_tls_state@TLVPPAGE
	ldr x0, [x0, _meh_tls_state@TLVPPAGEOFF]
	ldr x9, [x0]
	blr x9
	ldr x0, [x0, #24]
	ldp x29, x30, [sp], #16
	ret
.globl _meh_tls_alt_stack_set
_meh_tls_alt_stack_set:
	adrp x9, _meh_tls_multiworker_flag@PAGE
	ldr x9, [x9, _meh_tls_multiworker_flag@PAGEOFF]
	cbnz x9, 1f
	adrp x9, _meh_tls_fast_state@PAGE
	add x9, x9, _meh_tls_fast_state@PAGEOFF
	str x0, [x9, #24]
	ret
1:
	sub sp, sp, #32
	stp x29, x30, [sp, #16]
	str x19, [sp, #8]
	mov x19, x0
	adrp x0, _meh_tls_state@TLVPPAGE
	ldr x0, [x0, _meh_tls_state@TLVPPAGEOFF]
	ldr x9, [x0]
	blr x9
	str x19, [x0, #24]
	ldr x19, [sp, #8]
	ldp x29, x30, [sp, #16]
	add sp, sp, #32
	ret
.globl _meh_tls_multiworker_transition
_meh_tls_multiworker_transition:
	stp x29, x30, [sp, #-16]!
	adrp x0, _meh_tls_state@TLVPPAGE
	ldr x0, [x0, _meh_tls_state@TLVPPAGEOFF]
	ldr x9, [x0]
	blr x9
	adrp x9, _meh_tls_fast_state@PAGE
	add x9, x9, _meh_tls_fast_state@PAGEOFF
	ldp x10, x11, [x9]
	ldp x12, x13, [x9, #16]
	stp x10, x11, [x0]
	stp x12, x13, [x0, #16]
	adrp x9, _meh_tls_multiworker_flag@PAGE
	mov x10, #1
	str x10, [x9, _meh_tls_multiworker_flag@PAGEOFF]
	ldp x29, x30, [sp], #16
	ret

.globl _meh_stack_prepare
_meh_stack_prepare:
	stp x29, x30, [sp, #-112]!
	stp x19, x20, [sp, #16]
	stp x21, x22, [sp, #32]
	bl _meh_tls_alt_stack_get
	cbnz x0, 9f
	mov x0, #262144
	bl _mehfn.coroMemReserve
	cbz x0, 8f
	mov x19, x0
	mov x0, x19
	mov x1, #262144
	mov x2, #3
	bl _mehfn.coroMemCommit
	cbnz x0, 8f
	add x20, sp, #64
	str x19, [x20]
	mov x0, #262144
	str x0, [x20, #8]
	str wzr, [x20, #16]
	mov x0, x20
	mov x1, #0
	mov w16, #53
	movk w16, #0x200, lsl #16
	svc #0x80
	mov x0, x19
	bl _meh_tls_alt_stack_set
	add x21, sp, #88
	stp xzr, xzr, [x21]
	adrp x0, _meh_stack_growth_handler@PAGE
	add x0, x0, _meh_stack_growth_handler@PAGEOFF
	str x0, [x21]
	mov w0, #0x41
	str w0, [x21, #12]
	mov w0, #11
	mov x1, x21
	mov x2, #0
	// libc supplies the kernel-only signal trampoline for this public layout.
	bl _sigaction
	mov w0, #10
	mov x1, x21
	mov x2, #0
	bl _sigaction
	b 9f
8:
	bl _mehfn.meh_oom
9:
	ldp x21, x22, [sp, #32]
	ldp x19, x20, [sp, #16]
	ldp x29, x30, [sp], #112
	ret

.globl _meh_stack_growth_handler
_meh_stack_growth_handler:
	stp x29, x30, [sp, #-48]!
	str w0, [sp, #16]
	ldr x0, [x1, #24]
	mov x1, x2
	bl _mehfn.coroStackGrowthSignal
	cbnz w0, 1f
	ldr w0, [sp, #16]
	stp xzr, xzr, [sp, #32]
	add x1, sp, #32
	mov x2, #0
	bl _sigaction
	// Re-deliver through the BSD kill syscall rather than libc raise.
	mov w16, #20
	movk w16, #0x200, lsl #16
	svc #0x80
	str x0, [sp, #24]
	ldr w1, [sp, #16]
	ldr x0, [sp, #24]
	mov w16, #37
	movk w16, #0x200, lsl #16
	svc #0x80
1:
	ldp x29, x30, [sp], #48
	ret

.text
.globl _meh_process_peak_rss
_meh_process_peak_rss:
	sub sp, sp, #176
	stp x19, x30, [sp, #160]
	mov x0, #117
	mov x1, #0
	add x2, sp, #16
	mov x3, #0
	mov x4, #0
	mov x5, #0
	mov x6, #0
	bl _meh_syscall6
	cmp x0, #0
	b.ne 1f
	ldr x0, [sp, #48]
	b 2f
1:
	mov x0, #0
2:
	ldp x19, x30, [sp, #160]
	add sp, sp, #176
	ret
.globl _meh_native_cond_signal
_meh_native_cond_signal:
1:
	ldaxr w1, [x0]
	add w1, w1, #1
	stlxr w2, w1, [x0]
	cbnz w2, 1b
	mov x1, #4
	mov x2, #0
	b _os_sync_wake_by_address_any
.globl _meh_native_cond_broadcast
_meh_native_cond_broadcast:
1:
	ldaxr w1, [x0]
	add w1, w1, #1
	stlxr w2, w1, [x0]
	cbnz w2, 1b
	mov x1, #4
	mov x2, #0
	b _os_sync_wake_by_address_all
.globl _meh_native_cond_wait
_meh_native_cond_wait:
	stp x19, x20, [sp, #-32]!
	stp x21, x30, [sp, #16]
	mov x19, x0
	mov x20, x1
	ldr w21, [x19]
	mov x0, x20
	bl _meh_native_mutex_unlock
1:
	mov x0, x19
	uxtw x1, w21
	mov x2, #4
	mov x3, #0
	bl _os_sync_wait_on_address
	cbz w0, 2f
	ldr w1, [x19]
	cmp w1, w21
	b.eq 2f
	// A changed generation is a wake; other wait errors are treated as a
	// spurious wake and the scheduler will recheck its predicate.
2:
	mov x0, x20
	bl _meh_native_mutex_lock
	ldp x21, x30, [sp, #16]
	ldp x19, x20, [sp], #32
	ret
.globl _meh_native_mutex_lock
_meh_native_mutex_lock:
	b _os_unfair_lock_lock
.globl _meh_native_mutex_unlock
_meh_native_mutex_unlock:
	b _os_unfair_lock_unlock
.globl _meh_stage2_cond_signal
_meh_stage2_cond_signal:
1:
	ldaxr w1, [x0]
	add w1, w1, #1
	stlxr w2, w1, [x0]
	cbnz w2, 1b
	mov x2, x0
	mov x0, #516
	mov x1, #1
	mov x3, #0
	mov x4, #0
	mov x5, #0
	b _meh_syscall6
.globl _meh_stage2_cond_broadcast
_meh_stage2_cond_broadcast:
1:
	ldaxr w1, [x0]
	add w1, w1, #1
	stlxr w2, w1, [x0]
	cbnz w2, 1b
	mov x2, x0
	mov x0, #516
	mov x1, #0x101
	mov x3, #0
	mov x4, #0
	mov x5, #0
	b _meh_syscall6
.globl _meh_stage2_cond_wait
_meh_stage2_cond_wait:
	stp x19, x20, [sp, #-32]!
	stp x21, x30, [sp, #16]
	mov x19, x0
	mov x20, x1
	ldr w21, [x19]
	mov x0, x20
	bl _meh_stage2_mutex_unlock
1:
	mov x0, x19
	uxtw x1, w21
	mov x2, x0
	mov x3, x1
	mov x0, #515
	mov x1, #1
	mov x4, #0
	mov x5, #0
	bl _meh_syscall6
	cbz w0, 2f
	ldr w1, [x19]
	cmp w1, w21
	b.eq 2f
2:
	mov x0, x20
	bl _meh_stage2_mutex_lock
	ldp x21, x30, [sp, #16]
	ldp x19, x20, [sp], #32
	ret
.globl _meh_stage2_mutex_lock
_meh_stage2_mutex_lock:
	mov w10, #1
1:
	ldaxr w9, [x0]
	cbnz w9, 2f
	stxr w9, w10, [x0]
	cbnz w9, 1b
	ret
2:
	yield
	ldr w9, [x0]
	cbnz w9, 2b
	b 1b
.globl _meh_stage2_mutex_unlock
_meh_stage2_mutex_unlock:
	stlr wzr, [x0]
	ret
.globl _meh_native_thread_create
_meh_native_thread_create:
	stp x29, x30, [sp, #-16]!
	bl _pthread_create
	ldp x29, x30, [sp], #16
	ret
.globl _meh_native_thread_join
_meh_native_thread_join:
	stp x29, x30, [sp, #-16]!
	bl _pthread_join
	ldp x29, x30, [sp], #16
	ret
.globl _meh_native_thread_id
_meh_native_thread_id:
	// The TLS block is unique per OS thread and avoids the pthread_self ABI.
	stp x29, x30, [sp, #-16]!
	adrp x0, _meh_tls_state@TLVPPAGE
	ldr x0, [x0, _meh_tls_state@TLVPPAGEOFF]
	ldr x9, [x0]
	blr x9
	ldp x29, x30, [sp], #16
	ret
.globl _meh_native_page_size
_meh_native_page_size:
	mov w0, #16384
	ret
.globl _meh_native_processor_count
_meh_native_processor_count:
	// sysctl CTL_HW/HW_NCPU replaces the libc sysconf wrapper.
	sub sp, sp, #32
	mov w9, #6
	str w9, [sp]
	mov w9, #3
	str w9, [sp, #4]
	mov x9, #4
	str x9, [sp, #8]
	mov x0, sp
	mov x1, #2
	add x2, sp, #16
	add x3, sp, #8
	mov x4, #0
	mov x5, #0
	mov w16, #0
	movk w16, #0x200, lsl #16
	add x16, x16, #202
	svc #0x80
	b.cs 1f
	ldr w0, [sp, #16]
	add sp, sp, #32
	ret
1:
	mov w0, #1
	add sp, sp, #32
	ret
.globl _meh_relocate_address
_meh_relocate_address:
	add x0, x0, x1
	ret
.globl _meh_uc_pc
_meh_uc_pc:
	ldr x1, [x0, #48]
	ldr x0, [x1, #272]
	ret
.globl _meh_uc_sp
_meh_uc_sp:
	ldr x1, [x0, #48]
	ldr x0, [x1, #264]
	ret
.globl _meh_uc_fp
_meh_uc_fp:
	ldr x1, [x0, #48]
	ldr x0, [x1, #248]
	ret
.globl _meh_uc_set_sp
_meh_uc_set_sp:
	ldr x2, [x0, #48]
	str x1, [x2, #264]
	ret
.globl _meh_uc_set_fp
_meh_uc_set_fp:
	ldr x2, [x0, #48]
	str x1, [x2, #248]
	ret
.globl _meh_uc_set_stack_limit
_meh_uc_set_stack_limit:
	ldr x2, [x0, #48]
	str x1, [x2, #240]
	ret
.globl _meh_arena_assign
_meh_arena_assign:
	str x1, [x0, #208]
	str x1, [x0, #168]
	str x2, [x0, #200]
	str x2, [x0, #176]
	str xzr, [x0, #216]
	str xzr, [x0, #184]
	mov w3, #1
	str w3, [x0, #192]
	ret
.globl _meh_arena_clear
_meh_arena_clear:
	str xzr, [x0, #208]
	str xzr, [x0, #168]
	str xzr, [x0, #200]
	str xzr, [x0, #216]
	str wzr, [x0, #192]
	ret
.globl _meh_monotonic_ns
_meh_monotonic_ns:
	// XNU publishes the virtual counter offset in the arm64 commpage.
	// Read the offset twice so a sleep/wake update cannot produce a time
	// value from mixed generations. Use the architectural counter frequency.
	movz x3, #0xc000
	movk x3, #0xffff, lsl #16
	movk x3, #0xf, lsl #32
1:
	ldr x1, [x3, #0x88]
	mrs x0, CNTVCT_EL0
	ldr x2, [x3, #0x88]
	cmp x1, x2
	b.ne 1b
	add x0, x0, x1
	mrs x1, CNTFRQ_EL0
	cbz w1, 2f
	// Convert ticks to nanoseconds without overflowing the 64-bit product.
	udiv x2, x0, x1
	msub x4, x2, x1, x0
	mov w5, #0xca00
	movk w5, #0x3b9a, lsl #16
	mul x0, x2, x5
	mul x4, x4, x5
	udiv x4, x4, x1
	add x0, x0, x4
	ret
2:
	mov x0, #0
	ret
.globl _meh_stack_commit_growth
_meh_stack_commit_growth:
	mov x2, #3
	b _meh_mprotect
.globl _meh_stack_grow_more
_meh_stack_grow_more:
	stp x29, x30, [sp, #-80]!
	stp x19, x20, [sp, #16]
	stp x21, x22, [sp, #32]
	stp x23, x24, [sp, #48]
	stp x25, x26, [sp, #64]
	mov x19, x0
	mov x20, x1
	mov x21, x2
	ldr x22, [x19, #168]
	ldr x23, [x19, #184]
	mov x24, x23
1:
	cmp x24, x20
	b.ls 4f
	sub x25, x23, x24
	cmp x25, x21
	b.hs 4f
	mov x25, x24
	cmp x24, x21
	b.ls 2f
	sub x25, x24, x21
2:
	cmp x25, x22
	b.lo 4f
	sub x26, x24, x25
	mov x0, x25
	mov x1, x26
	mov w2, #3
	bl _meh_mprotect
	cbnz w0, 4f
	mov x24, x25
	b 1b
4:
	str x24, [x19, #184]
	mov x0, x24
	ldp x25, x26, [sp, #64]
	ldp x23, x24, [sp, #48]
	ldp x21, x22, [sp, #32]
	ldp x19, x20, [sp, #16]
	ldp x29, x30, [sp], #80
	ret

// Darwin mprotect is syscall 74. Keep the stack-growth path independent of
// the libc wrapper while preserving its three-argument ABI.
.globl _meh_mprotect
_meh_mprotect:
	mov x3, x2
	mov x2, x1
	mov x1, x0
	mov x0, #74
	mov x4, #0
	mov x5, #0
	mov x6, #0
	b _meh_syscall6
.globl _meh_memmove_bytes
_meh_memmove_bytes:
	cbz x2, 3f
	cmp x0, x1
	b.lo 1f
	add x3, x1, x2
	cmp x0, x3
	b.hs 1f
2:
	subs x2, x2, #1
	b.mi 3f
	ldrb w3, [x1, x2]
	strb w3, [x0, x2]
	b 2b
1:
	ldrb w3, [x1], #1
	strb w3, [x0], #1
	subs x2, x2, #1
	b.ne 1b
3:
	ret
.globl _meh_memzero_bytes
_meh_memzero_bytes:
	b _bzero
.globl _meh_relocate_frame_chain
_meh_relocate_frame_chain:
	// Walk the copied frame chain on the new stack. The saved frame pointers
	// are still old addresses, so they are validated against the old copied
	// range [copyLo, oldTop) (x0, x2) and then shifted by delta. x3 is the
	// top of the new stack.
	cmp x4, #0
	b.ge 4f
	neg x5, x4
	sub x6, x0, x5
	sub x1, x1, x5
	b 5f
4:
	add x6, x0, x4
	add x1, x1, x4
5:
	cmp x1, x6
	b.lo 8f
	add x7, x1, #8
	cmp x7, x3
	b.hi 8f
	ldr x8, [x1]
	cmp x8, x0
	b.lo 8f
	cmp x8, x2
	b.hs 8f
	cmp x4, #0
	b.ge 6f
	neg x5, x4
	sub x9, x8, x5
	b 7f
6:
	add x9, x8, x4
7:
	str x9, [x1]
	mov x1, x9
	b 5b
8:
	ret
.globl _meh_relocate_context
_meh_relocate_context:
	mov x4, #0
1:
	cmp x4, #80
	b.ge 3f
	// Saved general registers may contain private scalars, not just pointers.
	ldr x5, [x0, x4]
	add x6, x5, x3
	cmp x5, x1
	csel x6, x5, x6, lo
	cmp x5, x2
	csel x5, x5, x6, hs
	str x5, [x0, x4]
	add x4, x4, #8
	b 1b
3:
	ldr x5, [x0, #80]
	cmp x5, x1
	b.lo 6f
	cmp x5, x2
	b.hs 6f
	cmp x3, #0
	b.ge 7f
	neg x6, x3
	sub x5, x5, x6
	b 8f
7:
	add x5, x5, x3
8:
	str x5, [x0, #80]
6:
	ldr x5, [x0, #88]
	cmp x5, x1
	b.lo 9f
	cmp x5, x2
	b.hs 9f
	cmp x3, #0
	b.ge 10f
	neg x6, x3
	sub x5, x5, x6
	b 11f
10:
	add x5, x5, x3
11:
	str x5, [x0, #88]
9:
	ret
.globl _meh_ctx_switch
_meh_ctx_switch:
	stp x19, x20, [x0, #0]
	stp x21, x22, [x0, #16]
	stp x23, x24, [x0, #32]
	stp x25, x26, [x0, #48]
	stp x27, x28, [x0, #64]
	mov x2, sp
	str x2, [x0, #80]
	str x29, [x0, #88]
	str x30, [x0, #96]
	stp d8, d9, [x0, #104]
	stp d10, d11, [x0, #120]
	stp d12, d13, [x0, #136]
	stp d14, d15, [x0, #152]
	ldp x19, x20, [x1, #0]
	ldp x21, x22, [x1, #16]
	ldp x23, x24, [x1, #32]
	ldp x25, x26, [x1, #48]
	ldp x27, x28, [x1, #64]
	ldr x2, [x1, #80]
	mov sp, x2
	ldr x29, [x1, #88]
	ldr x30, [x1, #96]
	ldp d8, d9, [x1, #104]
	ldp d10, d11, [x1, #120]
	ldp d12, d13, [x1, #136]
	ldp d14, d15, [x1, #152]
	ret
.globl _meh_ctx_restore
_meh_ctx_restore:
	ldp x19, x20, [x0, #0]
	ldp x21, x22, [x0, #16]
	ldp x23, x24, [x0, #32]
	ldp x25, x26, [x0, #48]
	ldp x27, x28, [x0, #64]
	ldr x2, [x0, #80]
	mov sp, x2
	ldr x29, [x0, #88]
	ldr x30, [x0, #96]
	ldp d8, d9, [x0, #104]
	ldp d10, d11, [x0, #120]
	ldp d12, d13, [x0, #136]
	ldp d14, d15, [x0, #152]
	ret
.globl _meh_ctx_prepare
_meh_ctx_prepare:
	str x1, [x0, #0]
	str x4, [x0, #72]
	str x2, [x0, #80]
	str x3, [x0, #96]
	ret
.globl _meh_coro_context_sp
_meh_coro_context_sp:
	ldr x0, [x0, #80]
	ret
.globl _meh_current_sp
_meh_current_sp:
	mov x0, sp
	ret
.globl _meh_current_fp
_meh_current_fp:
	mov x0, x29
	ret
.globl _meh_coro_bootstrap
_meh_coro_bootstrap:
	mov x0, x19
	b _mehfn.coroStart
.globl _meh_coro_bootstrap_address
_meh_coro_bootstrap_address:
	adrp x0, _meh_coro_bootstrap@PAGE
	add x0, x0, _meh_coro_bootstrap@PAGEOFF
	ret
.globl _meh_coro_worker_thread_address
_meh_coro_worker_thread_address:
	adrp x0, _meh_coro_worker_thread_entry@PAGE
	add x0, x0, _meh_coro_worker_thread_entry@PAGEOFF
	ret
.globl _meh_coro_worker_thread_entry
_meh_coro_worker_thread_entry:
	stp x29, x30, [sp, #-32]!
	mov x29, sp
	str x28, [sp, #16]
	mov x28, xzr
	bl _mehfn.coroNativeWorkerThread
	ldr x28, [sp, #16]
	ldp x29, x30, [sp], #32
	ret
.globl _meh_runtime_entry_adapter
_meh_runtime_entry_adapter:
	br x0
.globl _meh_runtime_main
_meh_runtime_main:
	stp x29, x30, [sp, #-32]!
	mov x29, sp
	stp x19, x28, [sp, #16]
	mov x28, xzr
	mov x19, x0
	bl _mehfn.runtimeStartup
	mov x0, x19
	adrp x1, _meh_runtime_entry_adapter@PAGE
	add x1, x1, _meh_runtime_entry_adapter@PAGEOFF
	bl _mehfn.coroRuntimeMain
	ldp x19, x28, [sp, #16]
	ldp x29, x30, [sp], #32
	ret
.globl _meh_runtime_main_simple
_meh_runtime_main_simple:
	stp x29, x30, [sp, #-32]!
	mov x29, sp
	stp x19, x28, [sp, #16]
	mov x28, xzr
	mov x19, x0
	bl _mehfn.runtimeStartup
	mov x0, x19
	blr x0
	ldp x19, x28, [sp, #16]
	ldp x29, x30, [sp], #32
	ret
.globl _meh_morestack
_meh_morestack:
	// The migration entry is the low end of the copied image. Keep every
	// register restored after migration at or above that boundary.
	// The policy side of a stack migration is a normal Meh function and may
	// need more than the remaining bytes in a tiny arena slot. Keep the
	// migration frame on the per-thread emergency stack while retaining the
	// caller's frame and callee-saved registers on the old stack.
	sub sp, sp, #64
	str x0, [sp]
	str x19, [sp, #32]
	str x20, [sp, #40]
	str x21, [sp, #48]
	stp x29, x30, [sp, #16]
	mov x19, sp
	str x28, [x19, #8]
	mov x28, xzr
	bl _meh_tls_alt_stack_get
	cbz x0, 1f
	// meh_stack_prepare reserves a 256 KiB emergency stack and stores its
	// base in TLS. The top is kept 16-byte aligned for the AArch64 ABI.
	mov x20, x0
	mov x21, #262144
	add x20, x20, x21
	and x20, x20, #0xfffffffffffffff0
	mov sp, x20
1:
	ldr x0, [x19]
	ldr x2, [x19, #8]
	add x1, x19, #16
	bl _mehfn.coroMorestack
	mov x9, x0
	ldr x19, [x9, #16]
	ldr x20, [x9, #24]
	ldr x21, [x9, #32]
	ldp x29, x30, [x9]
	add sp, x9, #48
	br x30

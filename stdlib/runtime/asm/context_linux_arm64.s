.section .tbss,"awT",@nobits
.p2align 3
meh_tls_state:
	.zero 32

.text
.globl meh_frame_base
meh_frame_base:
	mov x0, sp
	ret
.globl meh_tls_multiworker_transition
meh_tls_multiworker_transition:
	ret
// Keep fallbacks for minimal links while allowing a static libc definition.
.weak strlen
strlen:
	mov x1, x0
1:
	ldrb w2, [x1], #1
	cbnz w2, 1b
	sub x0, x1, x0
	sub x0, x0, #1
	ret
.weak bzero
bzero:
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
.globl meh_tls_worker_get
meh_tls_worker_get:
	mrs x0, tpidr_el0
	adrp x1, :gottprel:meh_tls_state
	ldr x1, [x1, #:gottprel_lo12:meh_tls_state]
	add x0, x0, x1
	ldr x0, [x0]
	ret
.globl meh_tls_worker_set
meh_tls_worker_set:
	stp x19, x30, [sp, #-16]!
	mov x19, x0
	mrs x0, tpidr_el0
	adrp x1, :gottprel:meh_tls_state
	ldr x1, [x1, #:gottprel_lo12:meh_tls_state]
	add x0, x0, x1
	str x19, [x0]
	ldp x19, x30, [sp], #16
	ret
.globl meh_tls_coro_get
meh_tls_coro_get:
	mrs x0, tpidr_el0
	adrp x1, :gottprel:meh_tls_state
	ldr x1, [x1, #:gottprel_lo12:meh_tls_state]
	add x0, x0, x1
	ldr x0, [x0, #8]
	ret
.globl meh_tls_coro_set
meh_tls_coro_set:
	stp x19, x30, [sp, #-16]!
	mov x19, x0
	mrs x0, tpidr_el0
	adrp x1, :gottprel:meh_tls_state
	ldr x1, [x1, #:gottprel_lo12:meh_tls_state]
	add x0, x0, x1
	str x19, [x0, #8]
	ldp x19, x30, [sp], #16
	ret
.globl meh_tls_stack_limit_get
meh_tls_stack_limit_get:
	mov x0, x28
	ret
.globl meh_stack_limit
meh_stack_limit:
	b meh_tls_stack_limit_get
.globl meh_tls_stack_limit_set
meh_tls_stack_limit_set:
	mov x28, x0
	ret
.globl meh_tls_alt_stack_get
meh_tls_alt_stack_get:
	mrs x0, tpidr_el0
	adrp x1, :gottprel:meh_tls_state
	ldr x1, [x1, #:gottprel_lo12:meh_tls_state]
	add x0, x0, x1
	ldr x0, [x0, #24]
	ret
.globl meh_tls_alt_stack_set
meh_tls_alt_stack_set:
	stp x19, x30, [sp, #-16]!
	mov x19, x0
	mrs x0, tpidr_el0
	adrp x1, :gottprel:meh_tls_state
	ldr x1, [x1, #:gottprel_lo12:meh_tls_state]
	add x0, x0, x1
	str x19, [x0, #24]
	ldp x19, x30, [sp], #16
	ret

.globl meh_stack_prepare
meh_stack_prepare:
	stp x29, x30, [sp, #-256]!
	stp x19, x20, [sp, #16]
	stp x21, x22, [sp, #32]
	bl meh_tls_alt_stack_get
	cbnz x0, 9f
	mov x0, #262144
	bl mehfn.coroMemReserve
	cbz x0, 8f
	mov x19, x0
	mov x0, x19
	mov x1, #262144
	mov x2, #3
	bl mehfn.coroMemCommit
	cbnz x0, 8f
	add x20, sp, #64
	str x19, [x20]
	str wzr, [x20, #8]
	mov x0, #262144
	str x0, [x20, #16]
	mov x0, x20
	mov x1, #0
	mov x8, #132
	svc #0
	mov x0, x19
	bl meh_tls_alt_stack_set
	add x21, sp, #96
	stp xzr, xzr, [x21, #0]
	stp xzr, xzr, [x21, #16]
	stp xzr, xzr, [x21, #32]
	stp xzr, xzr, [x21, #48]
	stp xzr, xzr, [x21, #64]
	stp xzr, xzr, [x21, #80]
	stp xzr, xzr, [x21, #96]
	stp xzr, xzr, [x21, #112]
	str xzr, [x21, #128]
	adrp x0, :got:meh_stack_growth_handler
	ldr x0, [x0, :got_lo12:meh_stack_growth_handler]
	str x0, [x21]
	// Linux rt_sigaction uses handler, flags, restorer and a compact
	// kernel sigset.  Do not pass the larger libc sigaction layout.
	mov w0, #4
	movk w0, #0x0c00, lsl #16
	str w0, [x21, #8]
	adrp x0, :got:meh_signal_restorer
	ldr x0, [x0, :got_lo12:meh_signal_restorer]
	str x0, [x21, #16]
	mov w0, #11
	mov x1, x21
	mov x2, #0
	mov x3, #8
	mov x8, #134
	svc #0
	mov w0, #10
	mov x1, x21
	mov x2, #0
	mov x3, #8
	mov x8, #134
	svc #0
	b 9f
8:
	bl mehfn.meh_oom
9:
	ldp x21, x22, [sp, #32]
	ldp x19, x20, [sp, #16]
	ldp x29, x30, [sp], #256
	ret

.globl meh_stack_growth_handler
meh_stack_growth_handler:
	stp x29, x30, [sp, #-32]!
	str w0, [sp, #16]
	ldr x0, [x1, #16]
	mov x1, x2
	bl mehfn.coroStackGrowthSignal
	cbnz w0, 1f
	// Restore the default action and re-deliver the signal without libc.
	add x1, sp, #0
	stp xzr, xzr, [x1]
	ldr w0, [sp, #16]
	mov x2, #0
	mov x3, #8
	mov x8, #134
	svc #0
	mov x8, #172
	svc #0
	mov x1, x0
	ldr w0, [sp, #16]
	mov x2, x0
	mov x0, x1
	mov x1, x2
	mov x8, #129
	svc #0
1:
	ldp x29, x30, [sp], #32
	ret

.p2align 2
meh_signal_restorer:
	mov x8, #139
	svc #0

.globl meh_process_peak_rss
meh_process_peak_rss:
	sub sp, sp, #176
	stp x19, x30, [sp, #160]
	mov w0, #0
	add x1, sp, #16
	mov x8, #165
	svc #0
	cbnz w0, 1f
	ldr x0, [sp, #48]
	lsl x0, x0, #10
	b 2f
1:
	mov x0, #0
2:
	ldp x19, x30, [sp, #160]
	add sp, sp, #176
	ret
.globl meh_native_mutex_lock
meh_native_mutex_lock:
	mov w1, #1
1:
	ldaxr w2, [x0]
	cbnz w2, 4f
	stxr w3, w1, [x0]
	cbnz w3, 1b
	ret
4:
	clrex
	// futex returns in x0. Preserve the futex word for the acquire retry.
	mov x9, x0
	mov w1, #128
	mov w2, #1
	mov x3, #0
	mov x4, #0
	mov x5, #0
	mov x8, #98
	svc #0
	mov x0, x9
	b 1b
.globl meh_native_mutex_unlock
meh_native_mutex_unlock:
	mov w1, #0
1:
	ldaxr w2, [x0]
	cbz w2, 3f
	stlxr w3, w1, [x0]
	cbnz w3, 1b
	mov w1, #129
	mov w2, #1
	mov w3, #1
	mov x4, #0
	mov x5, #0
	mov x8, #98
	svc #0
	ret
	3:
	clrex
	ret
.globl meh_native_thread_create
meh_native_thread_create:
	// pthread supplies a complete libc TLS block as well as this object's
	// local-exec Meh TLS storage.  A raw clone with CLONE_SETTLS replaces
	// libc's thread pointer and makes allocator calls in the worker unsafe.
	stp x29, x30, [sp, #-16]!
	bl pthread_create
	ldp x29, x30, [sp], #16
	ret
.globl meh_native_thread_join
meh_native_thread_join:
	stp x29, x30, [sp, #-16]!
	bl pthread_join
	ldp x29, x30, [sp], #16
	ret
.globl meh_native_cond_signal
meh_native_cond_signal:
	ldaxr w1, [x0]
	add w1, w1, #1
	stlxr w2, w1, [x0]
	cbnz w2, meh_native_cond_signal
	mov w1, #129
	mov w2, #1
	mov w3, #1
	mov x4, #0
	mov x5, #0
	mov x8, #98
	svc #0
	ret
.globl meh_native_cond_broadcast
meh_native_cond_broadcast:
	ldaxr w1, [x0]
	add w1, w1, #1
	stlxr w2, w1, [x0]
	cbnz w2, meh_native_cond_broadcast
	mov w1, #129
	mov w2, #2147483647
	mov w3, #1
	mov x4, #0
	mov x5, #0
	mov x8, #98
	svc #0
	ret
.globl meh_native_cond_wait
meh_native_cond_wait:
	stp x19, x20, [sp, #-48]!
	stp x21, x30, [sp, #32]
	mov x19, x0
	mov x20, x1
	ldr w21, [x19]
	mov x0, x20
	bl meh_native_mutex_unlock
1:
	mov x0, x19
	mov w1, #128
	mov w2, w21
	mov w3, #0
	mov x4, #0
	mov x5, #0
	mov x8, #98
	svc #0
	ldr w1, [x19]
	cmp w1, w21
	b.eq 1b
	mov x0, x20
	bl meh_native_mutex_lock
	ldp x21, x30, [sp, #32]
	ldp x19, x20, [sp], #48
	ret
.globl meh_native_thread_id
meh_native_thread_id:
	mov x8, #178
	svc #0
	ret
.globl meh_native_page_size
meh_native_page_size:
	mov x0, #4096
	ret
.globl meh_native_processor_count
meh_native_processor_count:
	// sched_getaffinity(0, sizeof(cpu_set_t), mask) reports the CPUs
	// available to this process.  The old sysconf wrapper crossed libc for
	// this simple query; keep the fallback conservative if the mask cannot
	// be read.
	stp x29, x30, [sp, #-144]!
	mov x0, #0
	mov x1, #128
	add x2, sp, #16
	mov x8, #123
	svc #0
	cmp x0, #0
	b.le 3f
	mov x3, x0
	add x4, sp, #16
	mov x5, #0
	1:
	ldr x6, [x4], #8
	2:
	cbz x6, 4f
	add x5, x5, #1
	sub x6, x6, #1
	ands x6, x6, x6
	b.ne 2b
	4:
	sub x3, x3, #8
	cmp x3, #0
	b.gt 1b
	cbnz x5, 5f
	mov x5, #1
	5:
	mov x0, x5
	ldp x29, x30, [sp], #144
	ret
	3:
	mov x0, #1
	ldp x29, x30, [sp], #144
	ret
.globl meh_relocate_address
meh_relocate_address:
	add x0, x0, x1
	ret
.globl meh_uc_pc
meh_uc_pc:
	ldr x1, [x0, #40]
	ldr x0, [x1, #304]
	ret
.globl meh_uc_sp
meh_uc_sp:
	ldr x1, [x0, #40]
	ldr x0, [x1, #296]
	ret
.globl meh_uc_fp
meh_uc_fp:
	ldr x1, [x0, #40]
	ldr x0, [x1, #280]
	ret
.globl meh_uc_set_sp
meh_uc_set_sp:
	ldr x2, [x0, #40]
	str x1, [x2, #296]
	ret
.globl meh_uc_set_fp
meh_uc_set_fp:
	ldr x2, [x0, #40]
	str x1, [x2, #280]
	ret
.globl meh_uc_set_stack_limit
meh_uc_set_stack_limit:
	ldr x2, [x0, #40]
	str x1, [x2, #272]
	ret
.globl meh_arena_assign
meh_arena_assign:
	str x1, [x0, #208]
	str x1, [x0, #168]
	str x2, [x0, #200]
	str x2, [x0, #176]
	str xzr, [x0, #216]
	str xzr, [x0, #184]
	mov w3, #1
	str w3, [x0, #192]
	ret
.globl meh_arena_clear
meh_arena_clear:
	str xzr, [x0, #208]
	str xzr, [x0, #168]
	str xzr, [x0, #200]
	str xzr, [x0, #216]
	str wzr, [x0, #192]
	ret
.globl meh_monotonic_ns
meh_monotonic_ns:
	stp x29, x30, [sp, #-32]!
	mov w0, #1
	add x1, sp, #16
	mov x8, #113
	svc #0
	cbnz x0, 1f
	ldr x0, [sp, #16]
	mov w2, #0xca00
	movk w2, #0x3b9a, lsl #16
	mul x0, x0, x2
	ldr x1, [sp, #24]
	add x0, x0, x1
	ldp x29, x30, [sp], #32
	ret
1:
	mov x0, #0
	ldp x29, x30, [sp], #32
	ret
.globl meh_stack_commit_growth
meh_stack_commit_growth:
	mov x2, #3
	mov x8, #226
	svc #0
	ret
.globl meh_stack_grow_more
meh_stack_grow_more:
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
	bl meh_stack_commit_growth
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
.globl meh_memmove_bytes
meh_memmove_bytes:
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
.globl meh_memzero_bytes
meh_memzero_bytes:
	b bzero
.globl meh_relocate_frame_chain
meh_relocate_frame_chain:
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
.globl meh_relocate_context
meh_relocate_context:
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
.globl meh_ctx_switch
.type meh_ctx_switch,%function
meh_ctx_switch:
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
.globl meh_ctx_restore
meh_ctx_restore:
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
.globl meh_ctx_prepare
meh_ctx_prepare:
	str x1, [x0, #0]
	str x4, [x0, #72]
	str x2, [x0, #80]
	str x3, [x0, #96]
	ret
.globl meh_coro_context_sp
.type meh_coro_context_sp,%function
meh_coro_context_sp:
	ldr x0, [x0, #80]
	ret
.size meh_coro_context_sp, .-meh_coro_context_sp
.globl meh_current_sp
meh_current_sp:
	mov x0, sp
	ret
.globl meh_current_fp
meh_current_fp:
	mov x0, x29
	ret
.globl meh_coro_bootstrap
meh_coro_bootstrap:
	mov x0, x19
	b mehfn.coroStart
.globl meh_coro_bootstrap_address
meh_coro_bootstrap_address:
	adrp x0, :got:meh_coro_bootstrap
	ldr x0, [x0, :got_lo12:meh_coro_bootstrap]
	ret
.globl meh_coro_worker_thread_address
meh_coro_worker_thread_address:
	adrp x0, :got:meh_coro_worker_thread_entry
	ldr x0, [x0, :got_lo12:meh_coro_worker_thread_entry]
	ret
.globl meh_coro_worker_thread_entry
meh_coro_worker_thread_entry:
	mov x28, xzr
	b mehfn.coroNativeWorkerThread
.globl meh_runtime_entry_adapter
meh_runtime_entry_adapter:
	br x0
.globl meh_runtime_main
meh_runtime_main:
	mov x28, xzr
	stp x19, x30, [sp, #-16]!
	mov x19, x0
	bl mehfn.runtimeStartup
	mov x0, x19
	adrp x1, :got:meh_runtime_entry_adapter
	ldr x1, [x1, :got_lo12:meh_runtime_entry_adapter]
	bl mehfn.coroRuntimeMain
	ldp x19, x30, [sp], #16
	ret
.globl meh_runtime_main_simple
meh_runtime_main_simple:
	mov x28, xzr
	stp x19, x30, [sp, #-16]!
	mov x19, x0
	bl mehfn.runtimeStartup
	mov x0, x19
	blr x0
	ldp x19, x30, [sp], #16
	ret
.globl meh_morestack
.type meh_morestack,%function
meh_morestack:
	// The migration entry is the low end of the copied image. Keep every
	// register restored after migration at or above that boundary.
	// Keep the migration frame on the old stack, but run the policy-side
	// migration on the per-thread emergency stack when the old arena slot is
	// nearly exhausted.
	sub sp, sp, #64
	str x0, [sp]
	str x19, [sp, #32]
	str x20, [sp, #40]
	str x21, [sp, #48]
	stp x29, x30, [sp, #16]
	mov x19, sp
	str x28, [x19, #8]
	mov x28, xzr
	bl meh_tls_alt_stack_get
	cbz x0, 1f
	mov x20, x0
	mov x21, #262144
	add x20, x20, x21
	and x20, x20, #0xfffffffffffffff0
	mov sp, x20
1:
	ldr x0, [x19]
	ldr x2, [x19, #8]
	add x1, x19, #16
	bl mehfn.coroMorestack
	mov x9, x0
	ldr x19, [x9, #16]
	ldr x20, [x9, #24]
	ldr x21, [x9, #32]
	ldp x29, x30, [x9]
	add sp, x9, #48
	br x30
.size meh_morestack, .-meh_morestack

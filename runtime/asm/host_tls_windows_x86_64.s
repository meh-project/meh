.text
windows_tls_address:
	# PE loader TLS array and the module slot it assigned to _tls_index.
	movq %gs:88, %rax
	movl _tls_index(%rip), %r10d
	movq (%rax,%r10,8), %rax
	movl windows_runtime_tls_offset(%rip), %r10d
	addq %r10, %rax
	retq

.globl meh_tls_worker_get
meh_tls_worker_get:
	callq windows_tls_address
	movq (%rax), %rax
	retq

.globl meh_tls_worker_set
meh_tls_worker_set:
	callq windows_tls_address
	movq %rcx, (%rax)
	retq

.globl meh_tls_coro_get
meh_tls_coro_get:
	callq windows_tls_address
	movq 8(%rax), %rax
	retq

.globl meh_tls_coro_set
meh_tls_coro_set:
	callq windows_tls_address
	movq %rcx, 8(%rax)
	retq

.globl meh_stack_limit
.globl meh_tls_stack_limit_get
meh_stack_limit:
meh_tls_stack_limit_get:
	callq windows_tls_address
	movq 16(%rax), %rax
	retq

.globl meh_tls_stack_limit_set
meh_tls_stack_limit_set:
	callq windows_tls_address
	movq %rcx, 16(%rax)
	retq

.globl meh_tls_multiworker_transition
meh_tls_multiworker_transition:
	retq

.globl meh_current_fp
meh_current_fp:
	movq %rbp, %rax
	retq

.globl meh_relocate_address
meh_relocate_address:
	# Cancellation tables use signed offsets from the frame or table base.
	leaq (%rcx,%rdx), %rax
	retq

.data
.p2align 2
.globl _tls_index
_tls_index:
	.long 0

.section .tls,"dw"
.p2align 3
windows_tls_start:
windows_runtime_tls:
	.zero 24

.section .tls$ZZZ,"dw"
.p2align 3
windows_tls_end:
	.quad 0

.section .rdata,"dr"
.p2align 3
.globl _tls_used
_tls_used:
	.quad windows_tls_start, windows_tls_end, _tls_index, windows_tls_callbacks
	.long 0, 0x00400000
windows_tls_callbacks:
	.quad 0
windows_runtime_tls_offset:
	.secrel32 windows_runtime_tls

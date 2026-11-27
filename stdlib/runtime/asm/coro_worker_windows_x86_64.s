.text
.globl meh_coro_worker_thread_address
meh_coro_worker_thread_address:
	leaq mehfn.coroNativeWorkerThread(%rip), %rax
	retq

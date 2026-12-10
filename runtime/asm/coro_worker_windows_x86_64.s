.text
.globl meh_coro_worker_thread_address
meh_coro_worker_thread_address:
	leaq mehfn.coroNativeWorkerThread(%rip), %rax
	retq

.globl meh_windows_coro_start_address
meh_windows_coro_start_address:
	leaq mehfn.coroStart(%rip), %rax
	retq

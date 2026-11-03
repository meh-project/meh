#include <errno.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <time.h>
_Static_assert(ATOMIC_INT_LOCK_FREE == 2, "startup probe needs lock-free atomics");
static _Atomic unsigned done;
static uint64_t now_ns(void)
{
	struct timespec value;
#if defined(__APPLE__)
	clockid_t clock = CLOCK_MONOTONIC_RAW;
#else
	clockid_t clock = CLOCK_MONOTONIC;
#endif
	if (clock_gettime(clock, &value)) { perror("startup probe clock"); exit(2); }
	return (uint64_t)value.tv_sec * UINT64_C(1000000000) + (uint64_t)value.tv_nsec;
}
void meh_startup_probe_creator_wait(int64_t index)
{
	if (index != 0) return;
	uint64_t deadline = now_ns() + UINT64_C(5000000000);
	while (!atomic_load_explicit(&done, memory_order_acquire)) {
		if (now_ns() >= deadline) { fputs("startup probe: worker did not finish before count publication\n", stderr); exit(2); }
		struct timespec delay = {0, 1000000};
		if (nanosleep(&delay, 0) && errno != EINTR) { perror("startup probe sleep"); exit(2); }
	}
}
void meh_startup_probe_done(void)
{
	atomic_store_explicit(&done, 1, memory_order_release);
}

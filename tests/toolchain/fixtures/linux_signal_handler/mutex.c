#define _GNU_SOURCE
#include <linux/futex.h>
#include <pthread.h>
#include <sched.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdio.h>
#include <sys/syscall.h>
#include <time.h>
#include <unistd.h>

extern void meh_native_mutex_lock(uintptr_t), meh_native_mutex_unlock(uintptr_t);

struct mutex_probe {
	_Atomic uint32_t lock;
	uint32_t acquired;
};

static void *contend(void *argument)
{
	struct mutex_probe *probe = argument;
	meh_native_mutex_lock((uintptr_t)&probe->lock);
	probe->acquired = atomic_load_explicit(&probe->lock, memory_order_relaxed);
	meh_native_mutex_unlock((uintptr_t)&probe->lock);
	return NULL;
}

int check_native_mutex(void)
{
	struct mutex_probe probe = {0};
	meh_native_mutex_lock((uintptr_t)&probe.lock);
	pthread_t thread;
	int error = pthread_create(&thread, NULL, contend, &probe);
	if (error) { fprintf(stderr, "pthread_create: %d\n", error); return 1; }
	// A successful wake proves the contender entered the kernel futex wait.
	// Keep the lock held until then, so acquisition must retry after syscall.
	int woke = 0;
	for (int attempt = 0; attempt < 100000; ++attempt) {
		long result = syscall(SYS_futex, &probe.lock, FUTEX_WAKE_PRIVATE, 1, NULL, NULL, 0);
		if (result == 1) { woke = 1; break; }
		if (result < 0) { perror("futex wake"); break; }
		sched_yield();
	}
	meh_native_mutex_unlock((uintptr_t)&probe.lock);
	error = pthread_join(thread, NULL);
	if (error) { fprintf(stderr, "pthread_join: %d\n", error); return 1; }
	if (!woke || probe.acquired != 1 || atomic_load(&probe.lock) != 0) {
		fprintf(stderr, "contended mutex: woke=%d, acquired=%#x, final=%#x\n",
			woke, probe.acquired, atomic_load(&probe.lock));
		return 1;
	}
	return 0;
}

extern void meh_native_cond_wait(uintptr_t, uintptr_t);
extern void meh_native_cond_signal(uintptr_t), meh_native_cond_broadcast(uintptr_t);

struct condition_probe {
	_Atomic uint32_t lock, condition, ready;
	uint32_t acquired;
};

static void *condition_waiter(void *argument)
{
	struct condition_probe *probe = argument;
	meh_native_mutex_lock((uintptr_t)&probe->lock);
	atomic_store(&probe->ready, 1);
	meh_native_cond_wait((uintptr_t)&probe->condition, (uintptr_t)&probe->lock);
	probe->acquired = atomic_load(&probe->lock);
	meh_native_mutex_unlock((uintptr_t)&probe->lock);
	return NULL;
}

int check_native_condition(void)
{
	for (int broadcast = 0; broadcast < 2; ++broadcast) {
		struct condition_probe probe = {0};
		atomic_store(&probe.condition, 37);
		pthread_t thread;
		int error = pthread_create(&thread, NULL, condition_waiter, &probe);
		if (error) { fprintf(stderr, "pthread_create: %d\n", error); return 1; }
		struct timespec deadline, now;
		if (clock_gettime(CLOCK_MONOTONIC, &deadline)) { perror("clock_gettime"); return 1; }
		deadline.tv_sec += 2;
		int acquired = 0;
		for (;;) {
			uint32_t unlocked = 0;
			if (atomic_load(&probe.ready) && atomic_compare_exchange_strong(&probe.lock, &unlocked, 1)) {
				acquired = 1; break;
			}
			if (clock_gettime(CLOCK_MONOTONIC, &now)) { perror("clock_gettime"); return 1; }
			if (now.tv_sec > deadline.tv_sec || (now.tv_sec == deadline.tv_sec && now.tv_nsec >= deadline.tv_nsec)) break;
			sched_yield();
		}
		if (!acquired) { fputs("condition wait did not release its mutex\n", stderr); return 1; }
		if (broadcast) meh_native_cond_broadcast((uintptr_t)&probe.condition);
		else meh_native_cond_signal((uintptr_t)&probe.condition);
		meh_native_mutex_unlock((uintptr_t)&probe.lock);
		error = pthread_join(thread, NULL);
		if (error) { fprintf(stderr, "pthread_join: %d\n", error); return 1; }
		if (probe.acquired != 1 || atomic_load(&probe.lock) != 0 || atomic_load(&probe.condition) != 38) {
			fputs("condition wait did not preserve its sequence and reacquire its mutex\n", stderr); return 1;
		}
	}
	return 0;
}

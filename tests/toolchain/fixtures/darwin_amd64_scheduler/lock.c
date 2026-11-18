#include <pthread.h>
#include <sched.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdio.h>
#include <time.h>
#include <unistd.h>

extern void meh_stage2_mutex_lock(uint32_t *);
extern void meh_stage2_mutex_unlock(uint32_t *);
extern void meh_stage2_cond_wait(uint32_t *, uint32_t *);
extern void meh_stage2_cond_signal(uint32_t *);

static uint32_t mutex;
static atomic_int waiting;
static atomic_int entered;
static uint32_t condition;
static int signalled;

static void *contend(void *unused)
{
	(void)unused;
	atomic_store(&waiting, 1);
	meh_stage2_mutex_lock(&mutex);
	atomic_store(&entered, 1);
	meh_stage2_mutex_unlock(&mutex);
	return NULL;
}

static void *signal_waiter(void *unused)
{
	(void)unused;
	meh_stage2_mutex_lock(&mutex);
	signalled = 1;
	meh_stage2_cond_signal(&condition);
	meh_stage2_mutex_unlock(&mutex);
	return NULL;
}

int main(void)
{
	pthread_t worker;
	alarm(5);
	meh_stage2_mutex_lock(&mutex);
	if (pthread_create(&worker, NULL, contend, NULL) != 0)
		return 1;
	while (!atomic_load(&waiting))
		sched_yield();
	struct timespec window = { .tv_nsec = 50000000 };
	nanosleep(&window, NULL);
	int premature = atomic_load(&entered);
	meh_stage2_mutex_unlock(&mutex);
	if (pthread_join(worker, NULL) != 0 || !atomic_load(&entered))
		return 2;
	if (premature) {
		fputs("contending worker entered a held scheduler mutex\n", stderr);
		return 3;
	}
	meh_stage2_mutex_lock(&mutex);
	if (pthread_create(&worker, NULL, signal_waiter, NULL) != 0)
		return 4;
	while (!signalled)
		meh_stage2_cond_wait(&condition, &mutex);
	meh_stage2_mutex_unlock(&mutex);
	if (pthread_join(worker, NULL) != 0 || condition != 1)
		return 5;
	return 0;
}

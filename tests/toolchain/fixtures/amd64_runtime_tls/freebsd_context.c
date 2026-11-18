#include <assert.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

extern uintptr_t meh_stack_limit(void);
extern uintptr_t meh_tls_stack_limit_get(void);
extern void meh_uc_set_stack_limit(void *, uintptr_t);
extern void meh_ctx_prepare(uintptr_t *, uintptr_t, uintptr_t, void (*)(void), uintptr_t);
extern void meh_ctx_switch(uintptr_t *, uintptr_t *);
extern void meh_ctx_restore(uintptr_t *) __attribute__((noreturn));
extern void meh_relocate_context(uintptr_t *, uintptr_t, uintptr_t, intptr_t);
extern void meh_arena_assign(uintptr_t *, uintptr_t, uintptr_t);
extern void meh_arena_clear(uintptr_t *);
extern void meh_native_mutex_lock(void *);
extern void meh_native_mutex_unlock(void *);
extern void meh_native_cond_wait(void *, void *);
extern void meh_native_cond_broadcast(void *);

extern uintptr_t set_limit_with_r15(uintptr_t limit);
__asm__(
	".text\n"
	".globl set_limit_with_r15\n"
	"set_limit_with_r15:\n"
	"pushq %r15\n"
	"movq $0x12345678, %r15\n"
	"callq meh_tls_stack_limit_set\n"
	"movq %r15, %rax\n"
	"popq %r15\n"
	"retq\n");

// This control executes only the context, TLS and metadata routines. Any
// accidental entry into the allocator, scheduler or signal path must fail.
#define UNUSED_RUNTIME(name) \
	void name(void) __asm__("mehfn." #name); \
	void name(void) { abort(); }
UNUSED_RUNTIME(coroMemCommit)
UNUSED_RUNTIME(coroMemReserve)
UNUSED_RUNTIME(coroMorestack)
UNUSED_RUNTIME(coroNativeWorkerThread)
UNUSED_RUNTIME(coroRuntimeMain)
UNUSED_RUNTIME(coroStackGrowthSignal)
UNUSED_RUNTIME(coroStart)
UNUSED_RUNTIME(meh_oom)
UNUSED_RUNTIME(runtimeStartup)

static uintptr_t scheduler[9], coroutine[9];
static _Alignas(16) unsigned char stack[16384];
static unsigned phase;
static atomic_bool waiter_ready;
static unsigned mutex, condition;

static void set_limit(uintptr_t limit)
{
	assert(set_limit_with_r15(limit) == 0x12345678);
	assert(meh_stack_limit() == limit);
	assert(meh_tls_stack_limit_get() == limit);
}

static void entry(void)
{
	assert(meh_stack_limit() == 200);
	set_limit(201);
	phase = 1;
	meh_ctx_switch(coroutine, scheduler);
	assert(meh_stack_limit() == 201);
	phase = 2;
	meh_ctx_restore(scheduler);
}

static void *thread_entry(void *unused)
{
	(void)unused;
	assert(meh_stack_limit() == 0);
	set_limit(300);
	return NULL;
}

static void *waiter(void *unused)
{
	(void)unused;
	meh_native_mutex_lock(&mutex);
	atomic_store(&waiter_ready, 1);
	meh_native_cond_wait(&condition, &mutex);
	assert(mutex == 1 && condition == 1);
	meh_native_mutex_unlock(&mutex);
	return NULL;
}

int main(void)
{
	set_limit(100);
	pthread_t thread;
	assert(pthread_create(&thread, NULL, thread_entry, NULL) == 0);
	assert(pthread_join(thread, NULL) == 0);
	assert(meh_stack_limit() == 100);

	// A waiter must release the mutex without clearing the generation word.
	// Bound the independent C control when testing a broken provider.
	alarm(5);
	assert(pthread_create(&thread, NULL, waiter, NULL) == 0);
	while (!atomic_load(&waiter_ready)) {}
	meh_native_mutex_lock(&mutex);
	assert(condition == 0);
	meh_native_cond_broadcast(&condition);
	meh_native_mutex_unlock(&mutex);
	assert(pthread_join(thread, NULL) == 0);
	alarm(0);

	meh_ctx_prepare(coroutine, 0, (uintptr_t)(stack + sizeof(stack)), entry, 200);
	assert(coroutine[5] == 0 && coroutine[8] == 200);
	meh_ctx_switch(scheduler, coroutine);
	assert(phase == 1 && meh_stack_limit() == 100);
	assert(scheduler[8] == 100 && coroutine[8] == 201);
	set_limit(101);
	meh_ctx_switch(scheduler, coroutine);
	assert(phase == 2 && meh_stack_limit() == 101);

	uintptr_t signal_context[32], saved[32];
	memset(signal_context, 0xa5, sizeof(signal_context));
	memcpy(saved, signal_context, sizeof(saved));
	meh_uc_set_stack_limit(signal_context, 102);
	assert(meh_stack_limit() == 102);
	assert(memcmp(signal_context, saved, sizeof(saved)) == 0);

	uintptr_t relocated[9] = {0};
	relocated[6] = 1900;
	relocated[8] = 1100;
	meh_relocate_context(relocated, 1000, 2000, -200);
	assert(relocated[6] == 1700 && relocated[8] == 900);
	meh_relocate_context(relocated, 800, 1000, 500);
	assert(relocated[6] == 1700 && relocated[8] == 1400);

	uintptr_t sidecar[17] = {0};
	sidecar[8] = 201;
	sidecar[16] = 123;
	meh_arena_assign(sidecar, 1000, 2000);
	assert(sidecar[9] == 1000 && sidecar[10] == 2000 && sidecar[13] == 2000);
	assert(sidecar[12] == 1 && sidecar[14] == 1000);
	meh_arena_clear(sidecar);
	assert(sidecar[9] == 0 && sidecar[12] == 0 && sidecar[13] == 0 && sidecar[14] == 0);
	assert(sidecar[8] == 201 && sidecar[16] == 123);
	puts("FreeBSD amd64 stack limit, context switches, condition wait, relocation and TLS isolation passed");
}

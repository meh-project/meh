#define _POSIX_C_SOURCE 200809L
#include <pthread.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

#ifndef TLS_PREFIX
#define TLS_PREFIX "tls."
#endif
extern uint64_t worker(int64_t,uint64_t) __asm__(TLS_PREFIX "Worker");
extern uint64_t coroutine(int64_t,uint64_t) __asm__(TLS_PREFIX "Coroutine");
#ifdef RAW_TLS_CONTROL
extern uint64_t raw_worker(int64_t,uintptr_t,uint64_t) __asm__(TLS_PREFIX "RawWorker");
#endif
extern uintptr_t meh_tls_worker_get(void),meh_tls_coro_get(void),meh_tls_stack_limit_get(void);
extern void meh_tls_worker_set(uintptr_t),meh_tls_coro_set(uintptr_t);
uint64_t callback_frames(void) __asm__("mehfn.MehRuntimeAmd64CallbackFrames");
uint64_t callback_frames(void) { return CALLBACK_MARGIN; }
void meh_morestack(uint64_t reserve) {
	(void)reserve; fputs("TLS control requested growth on the host stack\n",stderr); exit(1);
}
void unexpected_root(uint64_t block) __asm__("mehfn.coroRootsPush");
void unexpected_pop(void) __asm__("mehfn.coroRootsPop");
void unexpected_root(uint64_t block) { (void)block; fputs("TLS host control registered coroutine roots\n",stderr); exit(1); }
void unexpected_pop(void) { fputs("TLS host control popped coroutine roots\n",stderr); exit(1); }
static pthread_barrier_t barrier;
static _Atomic unsigned failures;
static void *run(void *argument) {
	uintptr_t id=(uintptr_t)argument;
	uint64_t value=UINT64_C(0x8123456789000000)+4096*id,context=value+2048;
	if(meh_tls_worker_get() || meh_tls_coro_get() || meh_tls_stack_limit_get()) atomic_fetch_add(&failures,1);
	meh_tls_worker_set(value); meh_tls_coro_set(context);
	int rc=pthread_barrier_wait(&barrier);
	if(rc && rc!=PTHREAD_BARRIER_SERIAL_THREAD) atomic_fetch_add(&failures,1);
	const int64_t depths[]={0,1,40,160};
	for(unsigned index=0;index<sizeof depths/sizeof depths[0];++index) {
		int64_t n=depths[index];
		if(worker(n,value)!=value+(uint64_t)n || coroutine(n,context)!=context ||
			meh_tls_worker_get()!=value || meh_tls_coro_get()!=context || meh_tls_stack_limit_get())
			atomic_fetch_add(&failures,1);
#ifdef RAW_TLS_CONTROL
		uintptr_t cell=11,address=(uintptr_t)&cell;
		if(raw_worker(n,(uintptr_t)&address,value)!=11*(uint64_t)(n+1) || meh_tls_worker_get()!=value)
			atomic_fetch_add(&failures,1);
#endif
	}
	meh_tls_worker_set(0); meh_tls_coro_set(0);
	return NULL;
}
int main(void) {
	const unsigned counts[]={2,4,10};
	for(unsigned index=0;index<sizeof counts/sizeof counts[0];++index) {
		unsigned count=counts[index]; pthread_t threads[10];
		if(pthread_barrier_init(&barrier,NULL,count)) return 1;
		for(unsigned i=0;i<count;++i) if(pthread_create(&threads[i],NULL,run,(void *)(uintptr_t)(i+1))) return 1;
		for(unsigned i=0;i<count;++i) if(pthread_join(threads[i],NULL)) return 1;
		if(pthread_barrier_destroy(&barrier)) return 1;
	}
	if(failures) { fprintf(stderr,"native TLS: %u isolation or recursive ABI failures\n",(unsigned)failures); return 1; }
	return 0;
}

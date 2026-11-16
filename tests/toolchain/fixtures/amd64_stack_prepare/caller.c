#define _GNU_SOURCE
#include <assert.h>
#include <errno.h>
#include <pthread.h>
#include <signal.h>
#include <stdint.h>
#include <stdlib.h>
#include <sys/mman.h>
#include <sys/resource.h>
#include <sys/wait.h>
#include <unistd.h>
#include <stdio.h>
#include <string.h>

#ifdef OWNED_PREPARE
extern uint64_t prepare_owned(int64_t,uintptr_t,uint64_t) __asm__("mehfn.PrepareOwned");
static void check_owned(int64_t depth,uintptr_t id);
static void finish_owned(void);
#endif
#ifdef GLOBAL_PREPARE
extern void globals_init(uintptr_t,uint64_t) __asm__("mehfn.BootstrapGlobalsInit");
extern uint64_t globals_read(int64_t,uint64_t) __asm__("mehfn.BootstrapGlobalsRead");
extern void globals_clear(void) __asm__("mehfn.BootstrapGlobalsClear");
#endif

extern uint64_t prepare(int64_t,uint64_t) __asm__("mehfn.Prepare");
#ifdef RAW_PREPARE
extern uint64_t prepare_raw(int64_t,uintptr_t) __asm__("mehfn.PrepareRaw");
#endif
#ifdef WRAPPER_PREPARE
extern uint64_t hash_bytes(uintptr_t,int64_t) __asm__("mehfn.hashBytes");
#endif
extern uintptr_t meh_tls_alt_stack_get(void),meh_tls_stack_limit_get(void),meh_tls_coro_get(void);
extern void meh_tls_alt_stack_set(uintptr_t);
extern uintptr_t meh_current_sp(void);
extern void meh_tls_stack_limit_set(uintptr_t);
extern uint64_t bootstrap_frames(void) __asm__("mehfn.MehRuntimeAmd64BootstrapFrames");
void oom(void) __asm__("mehfn.meh_oom");
void oom(void) { _exit(71); }
_Bool unexpected_signal(uint64_t fault,uint64_t context) __asm__("mehfn.coroStackGrowthSignal");
_Bool unexpected_signal(uint64_t fault,uint64_t context) { (void)fault; (void)context; _exit(72); }
void meh_morestack(uint64_t reserve) { (void)reserve; _exit(73); }
void unexpected_roots(uint64_t block) __asm__("mehfn.coroRootsPush");
void unexpected_pop(void) __asm__("mehfn.coroRootsPop");
/* Root providers have no coroutine chain to modify on this host stack. */
void unexpected_roots(uint64_t block) { (void)block; if(meh_tls_stack_limit_get() || meh_tls_coro_get()) _exit(74); }
void unexpected_pop(void) { if(meh_tls_stack_limit_get() || meh_tls_coro_get()) _exit(74); }

static pthread_barrier_t barrier;
static uintptr_t stacks[10];
static unsigned thread_count;
static void *worker(void *argument)
{
	uintptr_t id=(uintptr_t)argument,cell=11,p=(uintptr_t)&cell;
	assert(!meh_tls_alt_stack_get() && !meh_tls_stack_limit_get() && !meh_tls_coro_get());
#ifdef RAW_PREPARE
	assert(prepare_raw(0,(uintptr_t)&p)==11);
#else
	(void)p;
	assert(prepare(0,id)==id);
#endif
	uintptr_t stack=meh_tls_alt_stack_get();
	assert(stack);
	stack_t state;
	assert(!sigaltstack(NULL,&state));
	assert(!(state.ss_flags&SS_DISABLE) && (uintptr_t)state.ss_sp==stack && state.ss_size==262144);
	stacks[id]=stack;
	int rc=pthread_barrier_wait(&barrier);
	assert(!rc || rc==PTHREAD_BARRIER_SERIAL_THREAD);
	for(unsigned i=0;i<thread_count;++i) if(i!=id) assert(stacks[i]!=stack);
	const int64_t depths[]={0,1,40,160};
	for(unsigned i=0;i<sizeof depths/sizeof depths[0];++i) {
		int64_t n=depths[i];
		assert(prepare(n,id)==id+(uint64_t)n);
#ifdef OWNED_PREPARE
		check_owned(n,id);
#ifdef GLOBAL_PREPARE
		assert(globals_read(n,UINT64_C(0x8123456789abcdef))==(uint64_t)n);
#endif
#endif
#ifdef RAW_PREPARE
		assert(prepare_raw(n,(uintptr_t)&p)==11*(uint64_t)(n+1));
#endif
		assert(meh_tls_alt_stack_get()==stack && !meh_tls_stack_limit_get() && !meh_tls_coro_get());
		#ifdef WRAPPER_PREPARE
		unsigned char data[37]; uint64_t expected=UINT64_C(1469598103934665603);
		for(unsigned j=0;j<sizeof data;++j) { data[j]=(unsigned char)(j+id); expected=(expected^data[j])*UINT64_C(1099511628211); }
		assert(hash_bytes((uintptr_t)data,sizeof data)==expected);
		assert(hash_bytes(0,0)==UINT64_C(1469598103934665603));
		#endif
	}
#ifdef OWNED_PREPARE
	finish_owned();
#endif
	state.ss_flags=SS_DISABLE;
	assert(!sigaltstack(&state,NULL));
	meh_tls_alt_stack_set(0);
	assert(!munmap((void *)stack,262144));
	return NULL;
}
#ifndef OMIT_OOM
static void check_query(void)
{
	/* This primitive runs before caller headroom is known. A normal
	 * prologue would request growth under this deliberately high limit. */
	meh_tls_stack_limit_set(meh_current_sp()+256);
	uint64_t frames=bootstrap_frames();
	meh_tls_stack_limit_set(0);
	assert(frames==1536);
}
static void check_oom(void)
{
	pid_t child=fork(); assert(child>=0);
	if(!child) {
		struct rlimit limit={0,0};
		if(setrlimit(RLIMIT_AS,&limit)) _exit(70);
		(void)prepare(0,0); _exit(75);
	}
	int status; pid_t result;
	do { result=waitpid(child,&status,0); } while(result<0 && errno==EINTR);
	assert(result==child && WIFEXITED(status) && WEXITSTATUS(status)==71);
}
#endif
int main(void)
{
#ifndef OMIT_OOM
	check_query();
	check_oom();
#endif
#ifdef GLOBAL_PREPARE
	uint64_t global_counter[5]={0,0,0,UINT64_C(0x8123456789abcdef),0};
	globals_init((uintptr_t)global_counter,global_counter[3]);
	assert(!global_counter[0]);
#endif
	const unsigned counts[]={2,4,10};
	for(unsigned item=0;item<sizeof counts/sizeof counts[0];++item) {
		thread_count=counts[item]; pthread_t threads[10];
		assert(!pthread_barrier_init(&barrier,NULL,thread_count));
		for(unsigned i=0;i<thread_count;++i) assert(!pthread_create(&threads[i],NULL,worker,(void *)(uintptr_t)i));
		for(unsigned i=0;i<thread_count;++i) assert(!pthread_join(threads[i],NULL));
		assert(!pthread_barrier_destroy(&barrier));
	}
#ifdef GLOBAL_PREPARE
	assert(!global_counter[0]);
	globals_clear();
	assert(global_counter[0]==1 && global_counter[1]==3 && !global_counter[2] && global_counter[4]==4);
	finish_owned();
	uintptr_t stack=meh_tls_alt_stack_get(); assert(stack);
	stack_t state={0}; state.ss_flags=SS_DISABLE;
	assert(!sigaltstack(&state,NULL)); meh_tls_alt_stack_set(0);
	assert(!munmap((void *)stack,262144));
#endif
	return 0;
}

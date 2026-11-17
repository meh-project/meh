#define _GNU_SOURCE
#include <pthread.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/wait.h>
#include <signal.h>
#include <dlfcn.h>
#include <unistd.h>
#include <sys/file.h>
#include <fcntl.h>
#include <errno.h>
#ifndef THREAD_PREFIX
#define THREAD_PREFIX "threads."
#endif
extern int64_t thread_call(int64_t,_Bool,uintptr_t,uintptr_t,uintptr_t) __asm__(THREAD_PREFIX "Call");
extern int64_t image_call(int64_t,uintptr_t,uintptr_t) __asm__(THREAD_PREFIX "Image");
extern int32_t lock_call(int64_t,int32_t,int32_t) __asm__(THREAD_PREFIX "Lock");
extern int32_t meh_native_flock_host(int32_t,int32_t);
extern int64_t meh_native_dladdr_host(uintptr_t,uintptr_t);
extern int64_t meh_native_thread_create(uintptr_t,uintptr_t,uintptr_t,uintptr_t);
extern int64_t meh_native_thread_join(uintptr_t,uintptr_t);
extern uintptr_t meh_tls_coro_get(void),meh_tls_worker_get(void),meh_tls_stack_limit_get(void);
extern void meh_tls_coro_set(uintptr_t),meh_tls_worker_set(uintptr_t),meh_tls_stack_limit_set(uintptr_t);
extern int64_t thread_on_stack(uintptr_t,int64_t (*)(void *),void *,uintptr_t *);
_Static_assert(sizeof(pthread_t)==sizeof(uintptr_t),"Linux amd64 thread handle width");
uint64_t callback_frames(void) __asm__("mehfn.MehRuntimeAmd64CallbackFrames");
uint64_t callback_frames(void) { return 768; }
void meh_morestack(uint64_t size) { (void)size; fputs("unexpected thread-control growth\n",stderr); _Exit(70); }
int __real_pthread_create(pthread_t *,const pthread_attr_t *,void *(*)(void *),void *);
int __real_pthread_join(pthread_t,void **);
int __real_dladdr(const void *,Dl_info *);
int __real_flock(int,int);
struct control { uintptr_t low,high,coro,worker; unsigned calls; int inject; };
static _Thread_local struct control *active;
static atomic_uint failures;
static void inspect_stack(void) {
	volatile unsigned char reserve[8192];
	memset((void *)reserve,0x5a,sizeof reserve); reserve[0]=1; reserve[8191]=2;
	uintptr_t address=(uintptr_t)&reserve[4096];
	if(meh_tls_stack_limit_get() || (address>=active->low && address<active->high) ||
		meh_tls_coro_get()!=active->coro || meh_tls_worker_get()!=active->worker) {
		fputs("libc thread call used coroutine stack or changed owner TLS\n",stderr); _Exit(71);
	}
	++active->calls;
}
int __wrap_pthread_create(pthread_t *thread,const pthread_attr_t *attributes,void *(*entry)(void *),void *argument) {
	if(active) { inspect_stack(); if(active->inject) return -17; }
	return __real_pthread_create(thread,attributes,entry,argument);
}
int __wrap_pthread_join(pthread_t thread,void **result) {
	if(active) { inspect_stack(); if(active->inject) return -19; }
	return __real_pthread_join(thread,result);
}
int __wrap_dladdr(const void *address,Dl_info *information) {
	if(active) inspect_stack();
	return __real_dladdr(address,information);
}
int __wrap_flock(int fd,int operation) {
	if(active) { inspect_stack(); if(active->inject) { errno=EINTR;return -1; } }
	return __real_flock(fd,operation);
}
static void *child(void *argument) {
	if(meh_tls_coro_get() || meh_tls_worker_get() || meh_tls_stack_limit_get()) atomic_fetch_add(&failures,1);
	// Exercise libc allocation with the new thread's actual TLS block.
	unsigned char *bytes=malloc(4096); if(!bytes) _Exit(72);
	memset(bytes,0xa5,4096); free(bytes);
	return argument;
}
struct invocation { int direct; _Bool join; uintptr_t thread,entry,argument; int64_t depth; int lookup; };
static int64_t invoke(void *argument) {
	struct invocation *call=argument;
	if(call->lookup==2) return call->direct ? meh_native_flock_host((int32_t)call->thread,(int32_t)call->argument) :
		lock_call(call->depth,(int32_t)call->thread,(int32_t)call->argument);
	if(call->lookup) {
		// Keep the C output buffer on the actual calling stack. The bridge
		// must write it without relocating or replacing that caller's image.
		Dl_info information={0};
		int64_t status=call->direct ? meh_native_dladdr_host(call->entry,(uintptr_t)&information) :
			image_call(call->depth,call->entry,(uintptr_t)&information);
		memcpy((void *)call->argument,&information,sizeof information); return status;
	}
	if(!call->direct) return thread_call(call->depth,call->join,call->thread,call->entry,call->argument);
	if(call->join) return meh_native_thread_join(call->thread,call->argument);
	return meh_native_thread_create(call->thread,0,call->entry,call->argument);
}
static void check(unsigned id,int direct,int tiny,int inject,int64_t depth) {
	uintptr_t scheduler[9]={0},descriptor[64]={0};
	size_t page=(size_t)sysconf(_SC_PAGESIZE),size=4*page;
	unsigned char *mapping=mmap(NULL,size+2*page,PROT_NONE,MAP_PRIVATE|MAP_ANONYMOUS,-1,0);
	if(mapping==MAP_FAILED || mprotect(mapping+page,size,PROT_READ|PROT_WRITE)) _Exit(72);
	struct control control={(uintptr_t)(mapping+page),(uintptr_t)(mapping+page+size),0,UINT64_C(0x8123456789abcdef),0,inject};
	if(tiny) { descriptor[1]=(uintptr_t)scheduler; control.coro=(uintptr_t)descriptor; }
	meh_tls_worker_set(control.worker); meh_tls_coro_set(control.coro);
	uintptr_t limit=tiny ? control.low+128 : 0; meh_tls_stack_limit_set(limit);
	active=&control;
	pthread_t thread=0; void *result=NULL;
	uintptr_t value=UINT64_C(0x8123456700000000)+id;
	struct invocation call={direct,0,(uintptr_t)&thread,(uintptr_t)child,value,depth,0};
	int64_t status=tiny ? thread_on_stack(control.high,invoke,&call,scheduler) : invoke(&call);
	if(status!=(inject ? -17 : 0)) atomic_fetch_add(&failures,1);
	if(!inject) { call.join=1; call.thread=(uintptr_t)thread; call.argument=(uintptr_t)&result; }
	else { call.join=1; call.thread=0; call.argument=0; }
	status=tiny ? thread_on_stack(control.high,invoke,&call,scheduler) : invoke(&call);
	if(status!=(inject ? -19 : 0) || (!inject && (uintptr_t)result!=value)) atomic_fetch_add(&failures,1);
	if(control.calls!=2 || meh_tls_stack_limit_get()!=limit || meh_tls_coro_get()!=control.coro ||
		meh_tls_worker_get()!=control.worker) atomic_fetch_add(&failures,1);
	int lookup=1;
#ifdef LLVM_CONTROL
	// The LLVM source boundary calls public libc directly. Compare it on the
	// host stack; direct bridge controls still exercise the tiny stack.
	if(tiny && !direct) lookup=0;
#endif
	if(!inject && lookup) {
		const uintptr_t addresses[]={0,UINTPTR_MAX,(uintptr_t)printf,(uintptr_t)child};
		unsigned calls=control.calls;
		for(unsigned i=0;i<sizeof addresses/sizeof addresses[0];++i) {
			Dl_info expected={0},actual={0};
			int wanted=__real_dladdr((void *)addresses[i],&expected);
			call.lookup=1; call.entry=addresses[i]; call.argument=(uintptr_t)&actual;
			status=tiny ? thread_on_stack(control.high,invoke,&call,scheduler) : invoke(&call);
			if(status!=wanted || memcmp(&actual,&expected,sizeof actual)) atomic_fetch_add(&failures,1);
		}
		if(control.calls!=calls+4 || meh_tls_stack_limit_get()!=limit || meh_tls_coro_get()!=control.coro ||
			meh_tls_worker_get()!=control.worker) atomic_fetch_add(&failures,1);
	}
	if(lookup) {
		char path[]="/tmp/meh-flock-XXXXXX";
		int first=mkstemp(path),second=open(path,O_RDWR|O_CLOEXEC);
		if(first<0 || second<0 || unlink(path)) _Exit(72);
		if(__real_flock(first,LOCK_EX|LOCK_NB)) _Exit(72);
		const int operations[]={LOCK_EX|LOCK_NB,LOCK_EX|LOCK_NB,LOCK_UN,LOCK_SH|LOCK_NB,LOCK_UN,LOCK_EX|LOCK_NB,INT32_MIN};
		const int expected_errno[]={EWOULDBLOCK,0,0,0,0,EBADF,EINVAL};
		unsigned calls=control.calls;
		for(unsigned i=0;i<sizeof operations/sizeof operations[0];++i) {
			if(i==1 && __real_flock(first,LOCK_UN)) _Exit(72);
			call.lookup=2;call.thread=(uintptr_t)(i==5 ? -1 : second);call.argument=(uintptr_t)operations[i];
			errno=0;
			status=tiny ? thread_on_stack(control.high,invoke,&call,scheduler) : invoke(&call);
			int wanted=inject ? EINTR : expected_errno[i];
			if(status!=(wanted ? -1 : 0) || errno!=wanted || meh_tls_stack_limit_get()!=limit ||
				meh_tls_coro_get()!=control.coro || meh_tls_worker_get()!=control.worker) atomic_fetch_add(&failures,1);
		}
		if(control.calls!=calls+7 || close(second) || close(first)) atomic_fetch_add(&failures,1);
	}
	for(unsigned i=0;i<9;++i) if(i!=6 && scheduler[i]) atomic_fetch_add(&failures,1);
	active=NULL; meh_tls_coro_set(0); meh_tls_worker_set(0); meh_tls_stack_limit_set(0);
	if(munmap(mapping,size+2*page)) _Exit(72);
}
static void *run(void *argument) {
	unsigned id=(unsigned)(uintptr_t)argument;
	for(int direct=0;direct<=1;++direct) for(int tiny=0;tiny<=1;++tiny)
		for(int inject=0;inject<=1;++inject) check(id,direct,tiny,inject,tiny ? 0 : 40);
	return NULL;
}
static int check_invalid_context(void) {
	for(int direct=0;direct<=1;++direct) for(int shape=0;shape<3;++shape) for(unsigned locking=0;locking<2;++locking) {
#ifdef LLVM_CONTROL
		/* The LLVM caller uses public libc; its direct bridge controls remain. */
		if(locking && !direct) continue;
#endif
		pid_t pid=fork(); if(pid<0) return 1;
		if(!pid) {
			uintptr_t descriptor[64]={0},scheduler[9]={0};
			if(shape==2) descriptor[1]=(uintptr_t)scheduler;
			meh_tls_coro_set(shape ? (uintptr_t)descriptor : 0); meh_tls_stack_limit_set(1);
			pthread_t thread=0;
			struct invocation call={direct,0,(uintptr_t)&thread,(uintptr_t)child,0,0,0};
			if(locking) { call.lookup=2;call.thread=(uintptr_t)-1;call.argument=LOCK_EX; }
			(void)invoke(&call); _Exit(73);
		}
		int status;
		if(waitpid(pid,&status,0)!=pid || !WIFSIGNALED(status) || WTERMSIG(status)!=SIGILL) {
			fputs("thread bridge accepted an absent scheduler context\n",stderr); return 1;
		}
	}
	return 0;
}
int main(void) {
	alarm(25);
	if(check_invalid_context()) return 1;
	const unsigned counts[]={2,4,10};
	for(unsigned row=0;row<sizeof counts/sizeof counts[0];++row) {
		pthread_t threads[10]; unsigned count=counts[row];
		for(unsigned i=0;i<count;++i) if(pthread_create(&threads[i],NULL,run,(void *)(uintptr_t)(i+1))) return 1;
		for(unsigned i=0;i<count;++i) if(pthread_join(threads[i],NULL)) return 1;
	}
	if(failures) { fprintf(stderr,"native thread controls: %u failures\n",(unsigned)failures); return 1; }
	return 0;
}

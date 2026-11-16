#define _GNU_SOURCE
#include <pthread.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/wait.h>
#include <signal.h>
#include <unistd.h>

#ifndef SWITCH_PREFIX
#define SWITCH_PREFIX "switches."
#endif
struct context { uint64_t rbx,rbp,r12,r13,r14,r15,sp,pc,limit; };
_Static_assert(sizeof(struct context)==72,"amd64 saved context");
extern void run(uintptr_t,uintptr_t) __asm__(SWITCH_PREFIX "Run");
extern void reset(uintptr_t) __asm__(SWITCH_PREFIX "Reset");
extern void meh_ctx_prepare(uintptr_t,uintptr_t,uintptr_t,uintptr_t,uintptr_t);
extern uintptr_t meh_coro_bootstrap_address(void),meh_tls_coro_get(void),meh_tls_stack_limit_get(void);
extern void meh_tls_coro_set(uintptr_t),meh_tls_stack_limit_set(uintptr_t);
extern void meh_relocate_frame_chain(uintptr_t,uintptr_t,uintptr_t,uintptr_t,int64_t);
extern void meh_relocate_context(uintptr_t,uintptr_t,uintptr_t,int64_t);
extern void root_relocate(uintptr_t,uintptr_t,int64_t) __asm__("rootabi.RootRelocate");
extern void root_resume(uintptr_t) __asm__("rootabi.RootResume");
static _Atomic unsigned failures;
static void fail(const char *message) { fprintf(stderr,"context switching: %s\n",message); atomic_fetch_add(&failures,1); }
void meh_morestack(uint64_t reserve) { (void)reserve; fputs("unexpected context-control growth\n",stderr); _Exit(73); }
static void put(unsigned char *p,size_t offset,uint64_t value) { memcpy(p+offset,&value,8); }
static uint64_t get(const unsigned char *p,size_t offset) { uint64_t value; memcpy(&value,p+offset,8); return value; }
/* OWNED_CONTEXT_PROVIDERS */
#ifndef LLVM_CONTROL
static unsigned chain_length(uintptr_t head,uintptr_t base,uintptr_t top) {
	unsigned count=0;
	while(head) {
		if(head<base || head+16>top || ++count>1024) return 0;
		head=*(uintptr_t *)head;
	}
	return count;
}
#endif
static void check_resume_owner(void) {
	unsigned char first[CORO_SIZE]={0},second[CORO_SIZE]={0},exec[EXEC_SIZE]={0};
	uintptr_t record[4]={123,1,0,8};
	put(second,0,(uintptr_t)exec);
	meh_tls_coro_set((uintptr_t)first); root_resume((uintptr_t)record);
	meh_tls_coro_set((uintptr_t)second); meh_tls_stack_limit_set(UINTPTR_MAX);
	root_resume((uintptr_t)record);
	meh_tls_stack_limit_set(0);
	if(get(exec,ROOT_OFFSET)!=(uintptr_t)record || record[0]!=123) fail("resume changed previous link or used stale owner");
	root_resume(0);
	if(get(exec,ROOT_OFFSET)!=(uintptr_t)record) fail("empty resume changed roots");
	meh_tls_coro_set(0); root_resume((uintptr_t)record);
}
struct handoff { uintptr_t coro; };
static void *resume_on_thread(void *argument) {
	struct handoff *handoff=argument; struct context scheduler={0};
	if(meh_tls_coro_get() || meh_tls_stack_limit_get()) fail("new thread inherited context TLS");
	reset(handoff->coro); run(handoff->coro,(uintptr_t)&scheduler);
	if(meh_tls_coro_get() || meh_tls_stack_limit_get()) fail("handoff did not restore host TLS");
	return NULL;
}
static void check_case(int64_t depth) {
	const size_t size=1024*1024;
	unsigned char *stack=malloc(size),*retired=NULL;
	unsigned char coro[512]={0},exec[EXEC_SIZE]={0}; struct context scheduler={0};
	if(!stack) { fail("stack allocation"); return; }
	uintptr_t base=(uintptr_t)stack,top=base+size;
	put(coro,0,(uintptr_t)exec); put(coro,272,top-32); put(coro,280,(uint64_t)depth);
#ifdef OWNED_CONTEXT_CONTROL
	struct allocations *allocations=calloc(1,sizeof *allocations); if(!allocations) _Exit(74);
	unsigned suspended_frees=0;
	put(coro,288,(uintptr_t)allocations);
#endif
	meh_ctx_prepare((uintptr_t)exec,(uintptr_t)coro,top,meh_coro_bootstrap_address(),base+4096);
	for(unsigned phase=1;phase<=3;++phase) {
		// Execute the production scheduler's per-run reset on the host stack.
		if(phase==2) {
			// Return to a different scheduler stack and TLS instance, then
			// resume on this thread again after the paused image is copied.
			pthread_t next; struct handoff handoff={(uintptr_t)coro};
			if(pthread_create(&next,NULL,resume_on_thread,&handoff) || pthread_join(next,NULL)) { fail("thread handoff"); _Exit(1); }
		} else {
			reset((uintptr_t)coro); run((uintptr_t)coro,(uintptr_t)&scheduler);
		}
		if(meh_tls_coro_get() || meh_tls_stack_limit_get() || get(coro,256)!=phase) {
			fail("wrong suspend/resume or host TLS restoration"); break;
		}
#ifdef OWNED_CONTEXT_CONTROL
		if(phase==1) suspended_frees=allocations->freed;
#ifndef BORROWED_CONTEXT_CONTROL
		if(suspended_frees) fail("owned values released before suspension");
#endif
		if(phase<3 && (get(coro,296) || allocations->count==allocations->freed || allocations->freed!=suspended_frees))
			fail("owned values released while suspended");
#endif
#ifndef LLVM_CONTROL
		uintptr_t head=get(exec,ROOT_OFFSET);
		if(phase<3 && chain_length(head,base,top)<2) {
			fail("lost suspended root chain"); break;
		}
		if(phase==2) {
			unsigned char *moved=malloc(size);
			if(!moved) { fail("moved allocation"); break; }
			memcpy(moved,stack,size); int64_t delta=(int64_t)((uintptr_t)moved-base);
			uintptr_t next_top=(uintptr_t)moved+size;
			meh_tls_coro_set((uintptr_t)coro);
			root_relocate(base,top,delta);
			meh_relocate_frame_chain(base,get(exec,8),top,next_top,delta);
			meh_relocate_context((uintptr_t)exec,base,top,delta);
			meh_tls_coro_set(0);
			memset(stack,0x5a,size); retired=stack; stack=moved; base=(uintptr_t)stack; top=next_top;
		}
#endif
	}
	if(get(coro,264)!=11+127*(uint64_t)(depth+1)) fail("wrong live GP/FP/stack argument or relocated frame address");
#ifdef OWNED_CONTEXT_CONTROL
	if(get(coro,296)!=(uint64_t)(depth+1) || get(coro,304)) fail("wrong owned destruction count or payload");
	if(!allocations->count || allocations->freed!=allocations->count) fail("owned context leaked allocations");
	if(get(coro,OWNED_CLEANUP_OFFSET)) fail("owned context left teardown registrations");
	for(unsigned i=0;i<allocations->count;++i) free(allocations->blocks[i].pointer);
	free(allocations);
#endif
	free(retired); free(stack);
}
static void *thread(void *unused) {
	(void)unused; check_resume_owner();
	const int64_t depths[]={0,1,40,160};
	for(unsigned i=0;i<sizeof depths/sizeof depths[0];++i) check_case(depths[i]);
	return NULL;
}
int main(void) {
#ifndef LLVM_CONTROL
	pid_t child=fork(); if(child<0) return 1;
	if(!child) { unsigned char coro[512]={0}; struct context context={0}; meh_tls_stack_limit_set(1); run((uintptr_t)coro,(uintptr_t)&context); _Exit(72); }
	int status; if(waitpid(child,&status,0)!=child || !WIFSIGNALED(status) || WTERMSIG(status)!=SIGILL) { fail("scheduler entry accepted active coroutine limit"); return 1; }
#endif
	const unsigned counts[]={2,4,10};
	for(unsigned row=0;row<sizeof counts/sizeof counts[0];++row) {
		pthread_t threads[10]; unsigned count=counts[row];
		for(unsigned i=0;i<count;++i) if(pthread_create(&threads[i],NULL,thread,NULL)) return 1;
		for(unsigned i=0;i<count;++i) if(pthread_join(threads[i],NULL)) return 1;
	}
	return failures ? 1 : 0;
}

#define _GNU_SOURCE
#define _POSIX_C_SOURCE 200809L
#include <pthread.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <sched.h>
#include <sys/syscall.h>
#include <unistd.h>
#include <string.h>
#include <time.h>
#include <errno.h>
#include <sys/mman.h>
#include <stddef.h>
#include <ucontext.h>
#include <sys/resource.h>

static int check_profile(unsigned count);
static void check_cstring(int64_t depth);

#ifndef TLS_PREFIX
#define TLS_PREFIX "tls."
#endif
extern uint64_t worker(int64_t,uint64_t) __asm__(TLS_PREFIX "Worker");
extern uint64_t coroutine(int64_t,uint64_t) __asm__(TLS_PREFIX "Coroutine");
extern uint64_t entry(int64_t,_Bool) __asm__(TLS_PREFIX "Entry");
extern int64_t crc_available(int64_t) __asm__(TLS_PREFIX "CrcAvailable");
extern int64_t crc_value(int64_t,uintptr_t,int64_t,int64_t,_Bool) __asm__(TLS_PREFIX "Crc");
extern void meh_coro_bootstrap(void),meh_coro_worker_thread_trampoline(void);
extern uint64_t context_sp(int64_t,uintptr_t) __asm__(TLS_PREFIX "Context");
extern uint64_t signal_word(int64_t,uintptr_t,_Bool) __asm__(TLS_PREFIX "Signal");
extern void signal_write(int64_t,uintptr_t,uint64_t,uint64_t) __asm__(TLS_PREFIX "SignalWrite");
extern uint64_t signal_limit(int64_t,uintptr_t,uint64_t) __asm__(TLS_PREFIX "SignalLimit");
extern void prepare_context(int64_t,uintptr_t,uint64_t,uint64_t,uint64_t,uint64_t) __asm__(TLS_PREFIX "Prepare");
extern void relocate_frames(int64_t,uint64_t,uint64_t,uint64_t,uint64_t,int64_t) __asm__(TLS_PREFIX "Frames");
extern void relocate_context(int64_t,uintptr_t,uint64_t,uint64_t,int64_t) __asm__(TLS_PREFIX "ContextMove");
extern uint64_t stack_limit(int64_t,uint64_t) __asm__(TLS_PREFIX "StackLimit");
extern int64_t kernel(int64_t,uint64_t,uint64_t,uint64_t,uint64_t,uint64_t,uint64_t,uint64_t) __asm__(TLS_PREFIX "Kernel");
extern uint64_t callback(int64_t,int64_t) __asm__(TLS_PREFIX "Callback");
extern int64_t query(int64_t,int64_t) __asm__(TLS_PREFIX "Query");
extern int64_t peak_rss(int64_t) __asm__(TLS_PREFIX "PeakRSS");
extern void arena_assign(int64_t,uintptr_t,uint64_t,uint64_t) __asm__(TLS_PREFIX "ArenaAssign");
extern void arena_clear(int64_t,uintptr_t) __asm__(TLS_PREFIX "ArenaClear");
extern uint64_t clock_value(int64_t) __asm__(TLS_PREFIX "Clock");
extern void memory_bytes(int64_t,uintptr_t,uintptr_t,uint64_t,_Bool) __asm__(TLS_PREFIX "Memory");
#ifdef RAW_TLS_CONTROL
extern uint64_t raw_worker(int64_t,uintptr_t,uint64_t) __asm__(TLS_PREFIX "RawWorker");
extern uint64_t raw_frame(uintptr_t,uint64_t,int64_t) __asm__(TLS_PREFIX "RawFrame");
extern uint64_t relocate(int64_t,uint64_t,int64_t) __asm__(TLS_PREFIX "Relocate");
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
// Independent C anchors identify the production assembly table's entries.
#define CALLBACK_ANCHOR(name,value) uint64_t name(void) __asm__("mehfn." #name); uint64_t name(void) { return value; }
CALLBACK_ANCHOR(resumeOwnedTeardown,1)
CALLBACK_ANCHOR(chanTeardownFinish,2)
CALLBACK_ANCHOR(listTeardownFinish,3)
CALLBACK_ANCHOR(mapTeardownFinish,4)
CALLBACK_ANCHOR(anyBoxTeardownFinish,5)
CALLBACK_ANCHOR(strRelease,6)
// Only address resolution is under test. The assembly targets are retained
// unchanged; entering either target would require the full scheduler contract.
void unexpected_bootstrap(void) __asm__("mehfn.coroStart");
void unexpected_worker(void) __asm__("mehfn.coroNativeWorkerThread");
void unexpected_bootstrap(void) { fputs("address getter entered bootstrap\n",stderr); exit(1); }
void unexpected_worker(void) { fputs("address getter entered worker\n",stderr); exit(1); }
static pthread_barrier_t barrier;
static _Atomic unsigned failures;
static void leaf_failure(const char *operation,int64_t depth) {
	fprintf(stderr,"runtime leaf %s depth=%lld: wrong result\n",operation,(long long)depth);
	atomic_fetch_add(&failures,1);
}
static void check_crc(int64_t depth) {
	const unsigned char *data=(const unsigned char *)"123456789";
	if(crc_available(depth)!=1 || crc_value(depth,(uintptr_t)data,9,0,0)!=INT64_C(0xcbf43926))
		leaf_failure("IEEE CRC32",depth);
	for(int64_t split=0;split<=9;++split) {
		int64_t state=crc_value(depth,(uintptr_t)data,split,UINT32_MAX,1);
		state=crc_value(depth,(uintptr_t)(data+split),9-split,state,1);
		if(((uint64_t)state^UINT32_MAX)!=UINT64_C(0xcbf43926)) leaf_failure("incremental IEEE CRC32",depth);
	}
	const int64_t seeds[]={0,1,UINT32_MAX,INT64_MAX,INT64_MIN,-1};
	const int64_t empty[]={0,-1,INT64_MIN};
	for(unsigned i=0;i<sizeof seeds/sizeof seeds[0];++i) {
		for(unsigned j=0;j<sizeof empty/sizeof empty[0];++j) {
			if(crc_value(depth,(uintptr_t)data,empty[j],seeds[i],0)!=0 ||
				crc_value(depth,(uintptr_t)data,empty[j],seeds[i],1)!=(uint32_t)seeds[i])
				leaf_failure("empty IEEE CRC32",depth);
		}
		if(crc_value(depth,0,9,seeds[i],0)!=0 || crc_value(depth,0,9,seeds[i],1)!=(uint32_t)seeds[i])
			leaf_failure("absent IEEE CRC32 range",depth);
	}
}
static void word(unsigned char *p,size_t offset,uint64_t value) { memcpy(p+offset,&value,8); }
static void flag(unsigned char *p,size_t offset,uint32_t value) { memcpy(p+offset,&value,4); }
static int system_clock(uint64_t *value) {
	struct timespec now;
	if(syscall(SYS_clock_gettime,CLOCK_MONOTONIC,&now)) return 0;
	*value=(uint64_t)now.tv_sec*UINT64_C(1000000000)+(uint64_t)now.tv_nsec; return 1;
}
struct context_prefix { uint64_t rbx,rbp,r12,r13,r14,r15,sp,pc,limit; };
_Static_assert(sizeof(struct context_prefix)==72 && offsetof(struct context_prefix,sp)==48,"Linux amd64 context ABI");
_Static_assert(offsetof(ucontext_t,uc_mcontext.gregs[REG_RSP])==160 &&
	offsetof(ucontext_t,uc_mcontext.gregs[REG_RBP])==120,"Linux amd64 signal ABI");
static void check_signal(int64_t depth) {
	struct { uint64_t before[2]; ucontext_t context; uint64_t after[2]; } actual,expected;
	const uint64_t values[]={0,1,UINT64_MAX,UINT64_C(0x8123456789abcdef),(uintptr_t)&actual};
	for(unsigned s=0;s<sizeof values/sizeof values[0];++s) {
		for(unsigned f=0;f<sizeof values/sizeof values[0];++f) {
			memset(&actual,0xa5,sizeof actual);
			word((unsigned char *)&actual.context,offsetof(ucontext_t,uc_mcontext.gregs[REG_RSP]),values[s]);
			word((unsigned char *)&actual.context,offsetof(ucontext_t,uc_mcontext.gregs[REG_RBP]),values[f]);
			memcpy(&expected,&actual,sizeof actual);
			if(signal_word(depth,(uintptr_t)&actual.context,0)!=values[s] ||
				signal_word(depth,(uintptr_t)&actual.context,1)!=values[f] || memcmp(&actual,&expected,sizeof actual))
				leaf_failure("signal context read",depth);
			signal_write(depth,(uintptr_t)&actual.context,values[f],values[s]);
			word((unsigned char *)&expected.context,offsetof(ucontext_t,uc_mcontext.gregs[REG_RSP]),values[f]);
			word((unsigned char *)&expected.context,offsetof(ucontext_t,uc_mcontext.gregs[REG_RBP]),values[s]);
			if(memcmp(&actual,&expected,sizeof actual)) leaf_failure("signal context write",depth);
			// On Linux the context operand is unused: this updates the TLS
			// limit that sigreturn preserves, without touching ucontext_t.
			if(signal_limit(depth,values[f],values[s])!=values[s] || meh_tls_stack_limit_get() ||
				memcmp(&actual,&expected,sizeof actual)) leaf_failure("signal stack limit",depth);
		}
	}
}
static void check_context(int64_t depth) {
	struct { uint64_t before[2]; struct context_prefix context; uint64_t after[2]; } actual,expected;
	const uint64_t values[]={0,1,UINT64_MAX,UINT64_C(0x8123456789abcdef),(uintptr_t)&actual};
	for(unsigned i=0;i<sizeof values/sizeof values[0];++i) {
		memset(&actual,0x5a,sizeof actual); memcpy(&expected,&actual,sizeof actual);
		actual.context.sp=expected.context.sp=values[i];
		if(context_sp(depth,(uintptr_t)&actual.context)!=values[i] || memcmp(&actual,&expected,sizeof actual))
			leaf_failure("context stack pointer",depth);
	}
	const uint64_t inputs[][4]={
		{0,0,0,0},{UINT64_MAX,1,UINT64_C(0x8123456789abcdef),7},
		{1,7,UINT64_MAX,UINT64_MAX},{UINT64_C(0xfedcba9876543210),8,1,0},
		{(uintptr_t)&actual,(uintptr_t)(&actual+1),(uintptr_t)prepare_context,UINT64_C(0x8123456789abcdef)}
	};
	for(unsigned i=0;i<sizeof inputs/sizeof inputs[0];++i) {
		memset(&actual,0xa5,sizeof actual); memcpy(&expected,&actual,sizeof actual);
		expected.context.rbx=inputs[i][0]; expected.context.r15=0;
		expected.context.sp=inputs[i][1]-8; expected.context.pc=inputs[i][2]; expected.context.limit=inputs[i][3];
		prepare_context(depth,(uintptr_t)&actual.context,inputs[i][0],inputs[i][1],inputs[i][2],inputs[i][3]);
		if(memcmp(&actual,&expected,sizeof actual)) leaf_failure("context preparation",depth);
	}
}
static void check_relocation(int64_t depth) {
	const int64_t deltas[]={0,1,-1,4096,-4096,INT64_MIN,INT64_MAX};
	const uint64_t base=UINT64_C(0x8123456789abc000),top=base+512;
	const uint64_t values[]={0,base-1,base,top-1,top,UINT64_MAX};
	for(unsigned d=0;d<sizeof deltas/sizeof deltas[0];++d) {
		uint64_t delta=(uint64_t)deltas[d];
		for(unsigned s=0;s<sizeof values/sizeof values[0];++s) {
			for(unsigned l=0;l<sizeof values/sizeof values[0];++l) {
				struct { uint64_t before[2]; struct context_prefix context; uint64_t after[2]; } actual,expected;
				memset(&actual,0xa5,sizeof actual);
				for(unsigned r=0;r<6;++r) word((unsigned char *)&actual.context,r*8,values[r]);
				actual.context.sp=values[s]; actual.context.limit=values[l]; actual.context.pc=base+16;
				memcpy(&expected,&actual,sizeof actual);
				for(unsigned r=0;r<6;++r) {
					uint64_t value=values[r];
					if(value>=base && value<top) word((unsigned char *)&expected.context,r*8,value+delta);
				}
				// The established context ABI adjusts the limit only when SP
				// belongs to the old range. PC and surrounding bytes never move.
				if(values[s]>=base && values[s]<top) {
					expected.context.sp+=delta;
					if(values[l]>=base && values[l]<top) expected.context.limit+=delta;
				}
				relocate_context(depth,(uintptr_t)&actual.context,base,top,deltas[d]);
				if(memcmp(&actual,&expected,sizeof actual)) leaf_failure("context relocation",depth);
			}
		}
		uint64_t actual[66],expected[66];
		uint64_t new_base=(uintptr_t)&actual[1],new_top=(uintptr_t)&actual[65];
		uint64_t old_base=new_base-delta,old_top=new_top-delta;
		// Addresses are virtual old-stack words. Adding delta maps them
		// onto this real buffer, including signed extreme deltas.
		const size_t starts[]={0,8,16,63,64};
		for(unsigned test=0;test<sizeof starts/sizeof starts[0];++test) {
			for(size_t i=0;i<66;++i) actual[i]=old_base+8*i;
			actual[9]=old_base+16*8; actual[17]=old_base+24*8;
			actual[25]=old_top; actual[64]=old_top;
			memcpy(expected,actual,sizeof actual);
			size_t start=starts[test];
			uint64_t fp=old_base+start*8;
			for(size_t offset=start;offset<64;) {
				uint64_t saved=expected[offset+1];
				if(saved<old_base || saved>=old_top) break;
				expected[offset+1]=saved+delta;
				offset=(size_t)((saved-old_base)/8);
			}
			relocate_frames(depth,old_base,fp,old_top,new_top,deltas[d]);
			if(memcmp(actual,expected,sizeof actual)) leaf_failure("frame chain relocation",depth);
		}
		// No complete saved word exists before the copied base or in
		// the final seven bytes. Neither case may dereference or write.
		const uint64_t outside[]={old_base-8,old_top-7};
		for(unsigned i=0;i<sizeof outside/sizeof outside[0];++i) {
			memcpy(expected,actual,sizeof actual);
			relocate_frames(depth,old_base,outside[i],old_top,new_top,deltas[d]);
			if(memcmp(actual,expected,sizeof actual)) leaf_failure("frame chain boundary",depth);
		}
	}
}
static void check_kernel(int64_t depth) {
	const uint64_t bait=UINT64_C(0xfedcba9876543210);
	if(kernel(depth,SYS_getpid,bait,1,2,3,4,5)!=getpid() ||
		kernel(depth,SYS_gettid,bait,1,2,3,4,5)!=syscall(SYS_gettid) ||
		kernel(depth,UINT64_MAX,bait,1,2,3,4,5)!=-ENOSYS)
		leaf_failure("kernel result",depth);
	uint64_t page=(uint64_t)sysconf(_SC_PAGESIZE);
	int64_t address=kernel(depth,SYS_mmap,0,page,PROT_READ|PROT_WRITE,MAP_PRIVATE|MAP_ANONYMOUS,UINT64_MAX,0);
	if(address<=0 || (uint64_t)address%page) { leaf_failure("kernel mmap",depth); return; }
	unsigned char *data=(void *)(uintptr_t)address;
	memset(data,0x5a,(size_t)page);
	if(kernel(depth,SYS_mprotect,(uint64_t)address,page,PROT_READ,bait,4,5)!=0 || data[0]!=0x5a || data[page-1]!=0x5a)
		leaf_failure("kernel mprotect",depth);
	if(kernel(depth,SYS_munmap,(uint64_t)address,page,bait,3,4,5)!=0) leaf_failure("kernel munmap",depth);
	/* A misaligned sixth kernel operand must reach R9 through the SysV
	 * stack argument. A lost operand would instead allocate a mapping. */
	address=kernel(depth,SYS_mmap,0,page,PROT_READ|PROT_WRITE,MAP_PRIVATE|MAP_ANONYMOUS,UINT64_MAX,1);
	if(address!=-EINVAL) {
		if(address>0) munmap((void *)(uintptr_t)address,(size_t)page);
		leaf_failure("kernel stack operand",depth);
	}
}
static void check_memory(int64_t depth) {
	const size_t lengths[]={0,1,7,8,15,16,31,32,65,129};
	// Forward/backward overlap, identical addresses, disjoint ranges and
	// clearing all retain the untouched bytes on both sides of the range.
	const size_t offsets[][2]={{32,40},{40,32},{32,32},{256,32},{32,0}};
	for(unsigned mode=0;mode<sizeof offsets/sizeof offsets[0];++mode) {
		for(unsigned item=0;item<sizeof lengths/sizeof lengths[0];++item) {
			unsigned char actual[512],expected[sizeof actual];
			for(size_t i=0;i<sizeof actual;++i) actual[i]=(unsigned char)(i*37+11);
			memcpy(expected,actual,sizeof actual);
			size_t count=lengths[item],destination=offsets[mode][0],source=offsets[mode][1];
			for(int64_t i=0;i<=depth;++i) {
				if(mode==4) memset(expected+destination,0,count);
				else memmove(expected+destination,expected+source,count);
			}
			memory_bytes(depth,(uintptr_t)(actual+destination),(uintptr_t)(actual+source),count,mode==4);
			if(memcmp(actual,expected,sizeof actual)) {
				fprintf(stderr,"runtime byte operation mode=%u count=%zu depth=%lld\n",mode,count,(long long)depth);
				atomic_fetch_add(&failures,1);
			}
		}
	}
	// The production ABI permits absent addresses for an empty range.
	memory_bytes(depth,0,0,0,0); memory_bytes(depth,0,0,0,1);
}
static void *run(void *argument) {
	uintptr_t id=(uintptr_t)argument;
	uint64_t value=UINT64_C(0x8123456789000000)+4096*id,context=value+2048;
	if(meh_tls_worker_get() || meh_tls_coro_get() || meh_tls_stack_limit_get()) atomic_fetch_add(&failures,1);
	meh_tls_worker_set(value); meh_tls_coro_set(context);
	int rc=pthread_barrier_wait(&barrier);
	if(rc && rc!=PTHREAD_BARRIER_SERIAL_THREAD) atomic_fetch_add(&failures,1);
	const int64_t depths[]={0,1,40,160};
	const uintptr_t callbacks[]={(uintptr_t)resumeOwnedTeardown,(uintptr_t)chanTeardownFinish,
		(uintptr_t)listTeardownFinish,(uintptr_t)mapTeardownFinish,(uintptr_t)anyBoxTeardownFinish,(uintptr_t)strRelease};
	const int64_t indices[]={INT64_MIN,-1,0,1,2,3,4,5,6,INT64_MAX};
	cpu_set_t available; CPU_ZERO(&available);
	int64_t processors=1;
	if(!sched_getaffinity(0,sizeof available,&available)) { processors=CPU_COUNT(&available); if(processors<1) processors=1; }
	const int64_t queries[]={sysconf(_SC_PAGESIZE),processors,syscall(SYS_gettid)};
	for(unsigned index=0;index<sizeof depths/sizeof depths[0];++index) {
		int64_t n=depths[index];
		struct rusage rss_before,rss_after;
		if(getrusage(RUSAGE_SELF,&rss_before)) { leaf_failure("peak RSS before",n); continue; }
		int64_t resident=peak_rss(n);
		if(getrusage(RUSAGE_SELF,&rss_after) || resident<=0 || resident%1024 ||
			resident<(int64_t)rss_before.ru_maxrss*1024 || resident>(int64_t)rss_after.ru_maxrss*1024)
			leaf_failure("peak RSS bytes",n);
		if(entry(n,0)!=(uintptr_t)meh_coro_bootstrap || entry(n,1)!=(uintptr_t)meh_coro_worker_thread_trampoline)
			leaf_failure("coroutine entry address",n);
		/* Small limits admit host recursion. Full-width words are tested at
		 * depth zero, with restoration before the next checked function. */
		uint64_t limit=16+id;
		if(stack_limit(n,limit)!=limit+(uint64_t)n || meh_tls_stack_limit_get()) leaf_failure("stack limit",n);
		const uint64_t limits[]={0,1,UINT64_MAX,UINT64_C(0x8123456789abcdef)};
		for(unsigned item=0;item<sizeof limits/sizeof limits[0];++item)
			if(stack_limit(0,limits[item])!=limits[item] || meh_tls_stack_limit_get()) leaf_failure("stack limit word",0);
		if(worker(n,value)!=value+(uint64_t)n || coroutine(n,context)!=context ||
			meh_tls_worker_get()!=value || meh_tls_coro_get()!=context || meh_tls_stack_limit_get())
			atomic_fetch_add(&failures,1);
		for(unsigned item=0;item<sizeof indices/sizeof indices[0];++item) {
			int64_t key=indices[item]; uintptr_t expected=0;
			if(key>=0 && (uint64_t)key<sizeof callbacks/sizeof callbacks[0]) expected=callbacks[key];
			if(callback(n,key)!=expected) atomic_fetch_add(&failures,1);
		}
		for(unsigned kind=0;kind<sizeof queries/sizeof queries[0];++kind)
			if(query(n,kind)!=queries[kind]) atomic_fetch_add(&failures,1);
		unsigned char actual[ARENA_EXEC_SIZE+32] __attribute__((aligned(16))),expected[sizeof actual];
		unsigned char *exec=actual+16,*wanted=expected+16;
		uint64_t slot=value+8192,stride=UINT64_C(0xfedcba9876543210);
		memset(actual,0x5A,sizeof actual); memcpy(expected,actual,sizeof actual);
		word(wanted,ARENA_GUARD_OFFSET,slot); word(wanted,ARENA_STACK_OFFSET,slot);
		word(wanted,ARENA_USABLE_OFFSET,stride); word(wanted,ARENA_RESERVATION_OFFSET,stride);
		word(wanted,ARENA_COMMITTED_OFFSET,0); word(wanted,ARENA_SCRUB_OFFSET,0); flag(wanted,ARENA_FLAG_OFFSET,1);
		arena_assign(n,(uintptr_t)exec,slot,stride);
		if(memcmp(actual,expected,sizeof actual)) leaf_failure("arena assign",n);
		memset(actual,0xA5,sizeof actual); memcpy(expected,actual,sizeof actual);
		word(wanted,ARENA_GUARD_OFFSET,0); word(wanted,ARENA_STACK_OFFSET,0);
		word(wanted,ARENA_USABLE_OFFSET,0); word(wanted,ARENA_SCRUB_OFFSET,0); flag(wanted,ARENA_FLAG_OFFSET,0);
		arena_clear(n,(uintptr_t)exec);
		if(memcmp(actual,expected,sizeof actual)) leaf_failure("arena clear",n);
		uint64_t before=0,after=0; int first=system_clock(&before);
		uint64_t observed=clock_value(n); int last=system_clock(&after);
		if(first && last ? observed<before || observed>after : observed!=0) leaf_failure("monotonic clock",n);
		check_memory(n);
		check_cstring(n);
		check_kernel(n);
		check_crc(n);
		check_context(n);
		check_signal(n);
		check_relocation(n);
		if(meh_tls_worker_get()!=value || meh_tls_coro_get()!=context) atomic_fetch_add(&failures,1);
#ifdef RAW_TLS_CONTROL
		uintptr_t cell=11,address=(uintptr_t)&cell;
		if(raw_worker(n,(uintptr_t)&address,value)!=11*(uint64_t)(n+1) || meh_tls_worker_get()!=value)
			atomic_fetch_add(&failures,1);
		if(raw_frame((uintptr_t)&address,value,n)!=11*(uint64_t)(n+1)) leaf_failure("frame address",n);
		const uint64_t addresses[]={0,1,UINT64_MAX,UINT64_C(0x8123456789abcdef)};
		const int64_t deltas[]={0,1,-1,INT64_MIN,INT64_MAX};
		for(unsigned a=0;a<sizeof addresses/sizeof addresses[0];++a)
			for(unsigned d=0;d<sizeof deltas/sizeof deltas[0];++d)
				if(relocate(n,addresses[a],deltas[d])!=addresses[a]+(uint64_t)deltas[d]) leaf_failure("address relocation",n);
#endif
	}
	meh_tls_worker_set(0); meh_tls_coro_set(0);
	return NULL;
}
extern void sync_value(int64_t,int64_t,uintptr_t,uintptr_t) __asm__(TLS_PREFIX "Sync");
extern void meh_native_mutex_lock(uintptr_t),meh_native_mutex_unlock(uintptr_t);
extern void meh_native_cond_signal(uintptr_t),meh_native_cond_broadcast(uintptr_t);
extern void meh_native_cond_wait(uintptr_t,uintptr_t);
struct sync_state { uint32_t mutex,condition; unsigned ready,released,woke; uint64_t total; int direct; };
static void sync_operation(struct sync_state *state,int kind) {
	uintptr_t mutex=(uintptr_t)&state->mutex,condition=(uintptr_t)&state->condition;
	if(!state->direct) { sync_value(40,kind,kind<2 ? mutex : condition,mutex); return; }
	if(kind==0) meh_native_mutex_lock(mutex);
	else if(kind==1) meh_native_mutex_unlock(mutex);
	else if(kind==2) meh_native_cond_signal(condition);
	else if(kind==3) meh_native_cond_broadcast(condition);
	else meh_native_cond_wait(condition,mutex);
}
static void *sync_waiter(void *argument) {
	struct sync_state *state=argument;
	for(unsigned i=0;i<100;++i) {
		sync_operation(state,0); ++state->total; sync_operation(state,1);
	}
	sync_operation(state,0); ++state->ready;
	while(!state->released) sync_operation(state,4);
	++state->woke; sync_operation(state,1);
	if(meh_tls_coro_get() || meh_tls_worker_get() || meh_tls_stack_limit_get())
		atomic_fetch_add(&failures,1);
	return NULL;
}
static int check_sync(unsigned count,int direct) {
	struct sync_state state={0}; state.direct=direct;
	pthread_t threads[10];
	// A deadlock is a failed control, never a successful timeout.
	alarm(30);
	for(unsigned i=0;i<count;++i) if(pthread_create(&threads[i],NULL,sync_waiter,&state)) return 1;
	for(;;) {
		sync_operation(&state,0);
		if(state.ready==count) break;
		sync_operation(&state,1); sched_yield();
	}
	state.released=1; sync_operation(&state,count==1 ? 2 : 3); sync_operation(&state,1);
	for(unsigned i=0;i<count;++i) if(pthread_join(threads[i],NULL)) return 1;
	alarm(0);
	if(state.woke!=count || state.total!=100*count || state.mutex || state.condition!=1) {
		fprintf(stderr,"synchronisation failed: threads=%u direct=%d ready=%u woke=%u total=%llu\n",
			count,direct,state.ready,state.woke,(unsigned long long)state.total); return 1;
	}
	return 0;
}
int main(void) {
	for(int direct=0;direct<=1;++direct) if(check_sync(1,direct)) return 1;
	const unsigned counts[]={2,4,10};
	for(unsigned index=0;index<sizeof counts/sizeof counts[0];++index) {
		unsigned count=counts[index]; pthread_t threads[10];
		if(check_profile(count)) { fprintf(stderr,"profiling controls failed at %u threads\n",count); return 1; }
		for(int direct=0;direct<=1;++direct) if(check_sync(count,direct)) return 1;
		if(pthread_barrier_init(&barrier,NULL,count)) return 1;
		for(unsigned i=0;i<count;++i) if(pthread_create(&threads[i],NULL,run,(void *)(uintptr_t)(i+1))) return 1;
		for(unsigned i=0;i<count;++i) if(pthread_join(threads[i],NULL)) return 1;
		if(pthread_barrier_destroy(&barrier)) return 1;
	}
	if(failures) { fprintf(stderr,"runtime leaves: %u isolation or recursive ABI failures\n",(unsigned)failures); return 1; }
	return 0;
}

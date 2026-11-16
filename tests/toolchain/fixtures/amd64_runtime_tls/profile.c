#include <signal.h>
#include <sys/time.h>
extern uint64_t cstring_length(int64_t,uintptr_t) __asm__(TLS_PREFIX "Length");
static void check_cstring(int64_t depth) {
	size_t page=(size_t)sysconf(_SC_PAGESIZE);
	unsigned char *mapping=mmap(NULL,3*page,PROT_NONE,MAP_PRIVATE|MAP_ANONYMOUS,-1,0);
	if(mapping==MAP_FAILED || mprotect(mapping+page,page,PROT_READ|PROT_WRITE)) _Exit(74);
	const size_t lengths[]={0,1,15,page-1};
	for(unsigned i=0;i<sizeof lengths/sizeof lengths[0];++i) {
		size_t length=lengths[i]; unsigned char *text=mapping+2*page-length-1;
		memset(text,0xff,length); text[length]=0;
		uint64_t expected=0; while(text[expected]) ++expected;
		if(cstring_length(depth,(uintptr_t)text)!=expected ||
			cstring_length(depth,(uintptr_t)(text+length))!=0) leaf_failure("C string length",depth);
	}
	if(munmap(mapping,3*page)) _Exit(74);
}
extern int64_t profile_call(int64_t,int64_t,_Bool) __asm__(TLS_PREFIX "Profile");
extern int64_t meh_profile_install(int64_t);
extern void meh_profile_disable(void);
extern void control_profile_signal(int,siginfo_t *,void *);
_Atomic uintptr_t samples __asm__("var.profileSamples");
_Atomic int64_t sample_count __asm__("var.profileCount");
_Atomic int64_t sample_capacity __asm__("var.profileCapacity");
_Atomic int64_t sample_enabled __asm__("var.profileEnabled");
_Static_assert(sizeof(_Atomic int64_t)==8,"profile word layout");
static void *profile_worker(void *unused) {
	(void)unused;
	for(unsigned i=0;i<16;++i) if(raise(SIGPROF)) atomic_fetch_add(&failures,1);
	return NULL;
}
static int check_profile(unsigned count) {
	struct sigaction previous;
	struct itimerval timer;
	if(sigaction(SIGPROF,NULL,&previous)) return 1;
	for(int direct=0;direct<=1;++direct) {
		if(direct ? meh_profile_install(60000000) : profile_call(40,60000000,0)) return 1;
		if(getitimer(ITIMER_PROF,&timer) || timer.it_interval.tv_sec!=60 || timer.it_interval.tv_usec || !timer.it_value.tv_sec) return 1;
		uint64_t buffer[9]; for(unsigned i=0;i<9;++i) buffer[i]=UINT64_C(0xfedcba9876543210);
		atomic_store(&sample_count,0); atomic_store(&sample_capacity,7);
		atomic_store(&samples,(uintptr_t)&buffer[1]); atomic_store(&sample_enabled,0);
		ucontext_t context={0}; const uint64_t pc=UINT64_C(0x8123456789abcdef);
		context.uc_mcontext.gregs[REG_RIP]=(greg_t)pc;
		control_profile_signal(SIGPROF,NULL,&context);
		if(sample_count) return 1;
		atomic_store(&sample_enabled,1); atomic_store(&samples,0);
		control_profile_signal(SIGPROF,NULL,&context);
		if(sample_count) return 1;
		atomic_store(&samples,(uintptr_t)&buffer[1]);
		control_profile_signal(SIGPROF,NULL,&context);
		if(sample_count!=1 || buffer[1]!=pc) return 1;
		pthread_t threads[10];
		for(unsigned i=0;i<count;++i) if(pthread_create(&threads[i],NULL,profile_worker,NULL)) return 1;
		for(unsigned i=0;i<count;++i) if(pthread_join(threads[i],NULL)) return 1;
		atomic_store(&sample_enabled,0);
		if(raise(SIGPROF) || sample_count!=(int64_t)(1+16*count) ||
			buffer[0]!=UINT64_C(0xfedcba9876543210) || buffer[8]!=UINT64_C(0xfedcba9876543210)) return 1;
		for(unsigned i=2;i<8;++i) if(!buffer[i] || buffer[i]==UINT64_C(0xfedcba9876543210)) return 1;
		if(direct) meh_profile_disable(); else if(profile_call(40,0,1)) return 1;
		if(getitimer(ITIMER_PROF,&timer) || timer.it_value.tv_sec || timer.it_value.tv_usec || timer.it_interval.tv_sec || timer.it_interval.tv_usec) return 1;
		atomic_store(&samples,0);
		if(direct ? meh_profile_install(0) : profile_call(1,0,0)) return 1;
		if(getitimer(ITIMER_PROF,&timer) || timer.it_value.tv_sec || timer.it_value.tv_usec) return 1;
	}
	if(sigaction(SIGPROF,&previous,NULL)) return 1;
	return 0;
}

#define _GNU_SOURCE
#include <inttypes.h>
#include <stdatomic.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/time.h>
#include <ucontext.h>

_Atomic uint64_t enabled __asm__("var.profileEnabled");
uintptr_t samples __asm__("var.profileSamples");
_Atomic uint64_t count __asm__("var.profileCount");
uint64_t capacity __asm__("var.profileCapacity");
extern int64_t meh_profile_install(int64_t);
extern void meh_profile_disable(void);
extern const char profile_test_begin[], profile_test_end[];

__attribute__((noinline)) static void spin(void)
{
	volatile uint64_t value=1;
	__asm__ volatile(".globl profile_test_begin\nprofile_test_begin:" ::: "memory");
	for(uint64_t i=0;i<30000000;i++)value=value*UINT64_C(1664525)+UINT64_C(1013904223);
	__asm__ volatile(".globl profile_test_end\nprofile_test_end:" ::: "memory");
}

int main(void)
{
#if defined(__aarch64__)
	_Static_assert(offsetof(ucontext_t,uc_mcontext.pc)==440,"Linux ARM64 PC offset");
#else
	_Static_assert(offsetof(ucontext_t,uc_mcontext.gregs[REG_RIP])==168,"Linux AMD64 PC offset");
#endif
	uint64_t buffer[64];
	const struct { const char *name; uint64_t enabled, capacity; int buffer; } cases[]={
		{"sampling",1,64,1},{"capacity",1,1,1},{"disabled",0,64,1},{"nil buffer",1,64,0}
	};
	for(unsigned c=0;c<sizeof cases/sizeof *cases;c++) {
		memset(buffer,0,sizeof buffer); count=0;enabled=cases[c].enabled;
		capacity=cases[c].capacity;samples=cases[c].buffer?(uintptr_t)buffer:0;
		if(meh_profile_install(1000)) { fputs("Cannot install CPU timer\n",stderr);return 1; }
		spin();meh_profile_disable();
		uint64_t seen=count;
		if(cases[c].enabled && cases[c].buffer) {
			if(seen<2) { fprintf(stderr,"Too few %s samples: %" PRIu64 "\n",cases[c].name,seen);return 1; }
			uint64_t retained=seen<capacity?seen:capacity;unsigned located=0;
			for(uint64_t i=0;i<retained;i++)
				if(buffer[i]>=(uintptr_t)profile_test_begin && buffer[i]<(uintptr_t)profile_test_end)located++;
			if(!located) { fprintf(stderr,"No sampled PC belongs to the CPU loop (%s)\n",cases[c].name);return 1; }
			for(uint64_t i=capacity;i<64;i++)if(buffer[i]) { fputs("Sample buffer overrun\n",stderr);return 1; }
		} else if(seen) { fprintf(stderr,"Unexpected %s samples\n",cases[c].name);return 1; }
		struct itimerval timer;
		if(getitimer(ITIMER_PROF,&timer) || timer.it_value.tv_sec || timer.it_value.tv_usec) {
			fputs("CPU timer remains active\n",stderr);return 1;
		}
		spin();if(count!=seen) { fputs("Sampling continued after disable\n",stderr);return 1; }
	}
	puts("Linux profiler: sampled PC, capacity, disabled/nil guards and timer shutdown passed");
	return 0;
}

#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

struct snapshot {
	uint64_t gp[18], vector[32][2], flags, stack, address, pc, callback_stack, calls;
};
_Static_assert(offsetof(struct snapshot, vector) == 144, "vector snapshot offset");
_Static_assert(offsetof(struct snapshot, flags) == 656, "flag snapshot offset");
_Static_assert(offsetof(struct snapshot, calls) == 696, "callback snapshot offset");
extern void run_bridge_case(void (*)(void), uint64_t, struct snapshot *);
extern const unsigned char bridge_probe_return[];
#define BRIDGE(n,s) extern void n(void) __asm__("_meh.tsan." s ".bridge")
BRIDGE(read1,"read1"); BRIDGE(write1,"write1"); BRIDGE(read2,"read2"); BRIDGE(write2,"write2");
BRIDGE(read4,"read4"); BRIDGE(write4,"write4"); BRIDGE(read8,"read8"); BRIDGE(write8,"write8");
BRIDGE(read16,"read16"); BRIDGE(write16,"write16"); BRIDGE(entry,"func.entry"); BRIDGE(leave,"func.exit");

int main(void)
{
	void (*bridges[])(void) = {read1,write1,read2,write2,read4,write4,read8,write8,read16,write16,entry,leave};
	for (unsigned bridge=0; bridge<sizeof bridges/sizeof bridges[0]; bridge++) {
		for (uint64_t flags=0; flags<16; flags++) {
			_Alignas(16) struct snapshot out;
			memset(&out,0,sizeof out);
			run_bridge_case(bridges[bridge],flags<<28,&out);
			for (unsigned reg=0; reg<18; reg++) if (out.gp[reg]!=100+reg) {
				fprintf(stderr,"bridge %u flags %llu: x%u changed\n",bridge,(unsigned long long)flags,reg); return 1;
			}
			for (unsigned reg=0; reg<32; reg++) for (unsigned lane=0; lane<2; lane++) if (out.vector[reg][lane]!=200+reg*2+lane) {
				fprintf(stderr,"bridge %u flags %llu: q%u lane %u changed\n",bridge,(unsigned long long)flags,reg,lane); return 1;
			}
			uint64_t pc=bridge<10?(uintptr_t)bridge_probe_return:101;
			if ((out.flags&UINT64_C(0xf0000000))!=(flags<<28) || out.calls!=1 || out.address!=100 || out.pc!=pc ||
				out.stack-out.callback_stack!=688 || (out.stack&15) || (out.callback_stack&15)) {
				fprintf(stderr,"bridge %u flags %llu: callback, stack or flags changed\n",bridge,(unsigned long long)flags); return 1;
			}
		}
	}
	puts("sanitizer bridges: 192 callback/register/flag cases passed");
	return 0;
}

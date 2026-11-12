#include <stdint.h>
#include <stdio.h>
struct large { int64_t x,y,z; };
extern struct large CMakeSeed(int64_t);
extern uint64_t CSaved(void);
struct mixed { double real; int64_t number; };
extern struct mixed CMakeMixed(void);
extern int64_t KernelMain(void) __asm__("mehfn.KernelMain");
int main(void)
{
	struct large p=CMakeSeed(-7);
	if (p.x!=-7 || p.y!=23 || p.z!=31 || !CSaved()) return 11;
	struct mixed q=CMakeMixed();
	if (q.real!=1.0+0x1p-30 || q.number!=515) return 14;
	int64_t result=KernelMain();
	printf("Owned record address identity: %lld\n",(long long)result);
	return result!=0;
}

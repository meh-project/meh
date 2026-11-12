#include <stdint.h>
#include <stdio.h>
extern int64_t KernelMain(void) __asm__("mehfn.KernelMain");
struct large { int64_t x,y,z; };
struct pair { int64_t a,b; };
struct outer { int64_t prefix; struct pair child; int64_t suffix; };
extern struct large CMakeSeed(int64_t);
extern struct outer CMakeNested(void);
int main(void)
{
	struct large large=CMakeSeed(17);
	struct outer outer=CMakeNested();
	if (large.x!=17 || large.y!=23 || large.z!=31 || outer.prefix!=11 || outer.child.a!=17 || outer.child.b!=23 || outer.suffix!=31) return 90;
	int64_t result=KernelMain();
	printf("Owned C result lifetimes: %lld\n",(long long)result);
	return result!=0;
}

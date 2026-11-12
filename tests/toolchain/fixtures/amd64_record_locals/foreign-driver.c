#include <stdint.h>
#include <stdio.h>
extern int64_t KernelMain(void) __asm__("mehfn.KernelMain");
extern double ForeignPreserve(int64_t,double) __asm__("mehfn.ForeignPreserve");
int main(void)
{
	if (CGPMixed(1,2,3,4,5,6,(struct IS){7,8.5},9.25)!=628.25) return 24;
	if (CFPMixed(1,2,3,4,5,6,7,8,(struct SI){9.5,10},11)!=1091.5) return 25;
	if (ForeignPreserve(-19,3.5)!=-52.5) return 23;
	int64_t result=KernelMain();
	printf("SysV record boundary result: %lld\n",(long long)result);
	return result!=0;
}

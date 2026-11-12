#include <stdint.h>
#include <stdio.h>
struct pair { int64_t x,y; };
extern int64_t KernelMain(void) __asm__("mehfn.KernelMain");
extern int64_t CopyParameter(struct pair *) __asm__("mehfn.CopyParameter");
extern struct pair *AddressedResult(struct pair *,int64_t) __asm__("mehfn.AddressedResult");
__attribute__((noinline)) static void clobber(void)
{
	volatile unsigned char bytes[1024];
	for (unsigned i=0;i<sizeof bytes;i++) bytes[i]=0xa5;
}
int main(void)
{
	struct pair input={-7,23},output={0};
	if (CopyParameter(&input)!=14 || input.x!=-7 || input.y!=23) return 23;
	if (AddressedResult(&output,17)!=&output) return 24;
	clobber();
	if (output.x!=23 || output.y!=26) return 25;
	int64_t result=KernelMain();
	printf("Record address result: %lld\n",(long long)result);
	return result!=0;
}

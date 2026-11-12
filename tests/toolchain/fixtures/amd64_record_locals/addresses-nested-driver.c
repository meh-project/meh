#include <stdint.h>
#include <stdio.h>
extern uint64_t Defaults(void) __asm__("mehfn.Defaults");
extern int64_t Copies(void) __asm__("mehfn.Copies");
extern int64_t Replacement(void) __asm__("mehfn.Replacement");
extern int64_t Result(void) __asm__("mehfn.Result");
extern int64_t KernelMain(void) __asm__("mehfn.KernelMain");
int main(void)
{
	uint64_t defaults=Defaults(); int64_t copies=Copies(),replacement=Replacement(),result=Result();
	printf("defaults=%llu copies=%lld replacement=%lld result=%lld\n",(unsigned long long)defaults,(long long)copies,(long long)replacement,(long long)result);
	return defaults!=0 || copies!=0 || replacement!=0 || result!=0 || KernelMain()!=0;
}

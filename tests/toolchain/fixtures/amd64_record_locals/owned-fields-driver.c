#include <stdint.h>
#include <stdbool.h>
#include <stdio.h>
extern int64_t KernelMain(void) __asm__("mehfn.KernelMain");
extern int64_t Parameters(void) __asm__("mehfn.Parameters");
struct flags { bool flag; double real; int64_t narrow; };
extern struct flags CMakeFlags(void);
int main(void)
{
	struct flags control=CMakeFlags();
	if (!control.flag || control.real!=1.0+0x1p-30 || control.narrow!=515) return 90;
	int64_t result=KernelMain();
	if (result==0) result=Parameters();
	printf("Owned nested record fields: %lld\n",(long long)result);
	return result!=0;
}

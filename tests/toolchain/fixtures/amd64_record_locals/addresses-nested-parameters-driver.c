#include <stdint.h>
#include <stdio.h>
extern int64_t KernelMain(void) __asm__("mehfn.KernelMain");
int main(void)
{
	int64_t result=KernelMain();
	printf("Nested record parameters and projections: %lld\n",(long long)result);
	return result!=0;
}

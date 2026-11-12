#include <stdint.h>
#include <stdio.h>
struct pair { int64_t x,y; };
extern int64_t Change(struct pair *) __asm__("mehfn.Change");
extern int64_t Copies(int64_t) __asm__("mehfn.Copies");
int main(void)
{
	const int64_t values[]={INT64_MIN,-65537,-1,0,1,65537,INT64_MAX};
	for (unsigned i=0;i<sizeof values/sizeof *values;i++) {
		struct pair p={values[i],23};
		if (Copies(values[i]) || Change(&p)!=(values[i]^23)) return 1;
	}
	puts("Basic record parameters: native/LLVM value copies and direct C transport passed without a heap provider");return 0;
}

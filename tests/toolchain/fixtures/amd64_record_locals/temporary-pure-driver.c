#include <stdint.h>
#include <stdio.h>
extern int64_t Sum(int64_t,int64_t) __asm__("mehfn.Sum");
int main(void)
{
	for (int64_t seed=-13;seed<=13;seed++) for (int64_t count=0;count<=64;count++) {
		int64_t expected=seed;
		for (int64_t i=0;i<count;i++) expected+=9*i+4;
		if (Sum(seed,count)!=expected) return 1;
	}
	puts("Temporary records: pure loops, inlined calls and argument staging pass");
	return 0;
}

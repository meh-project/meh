#include <stdint.h>
#include <stdio.h>
extern int64_t Accumulate(int64_t,int64_t) __asm__("mehfn.Accumulate");
extern int64_t Recreate(int64_t) __asm__("mehfn.Recreate");
int main(void)
{
	for (int64_t seed=-13;seed<=13;seed++) for (int64_t count=0;count<=12;count++) {
		int64_t expected=seed;
		for (int64_t i=0;i<count;i++) expected+=i*3+2;
		if (Accumulate(seed,count)!=expected) { fprintf(stderr,"record loop failed: %lld/%lld\n",(long long)seed,(long long)count);return 1; }
	}
	for (int64_t count=0;count<=64;count++) {
		int64_t expected=0; for (int64_t i=0;i<count;i++) expected+=i*3+3;
		if (Recreate(count)!=expected) { fprintf(stderr,"record recreation failed: %lld\n",(long long)count);return 1; }
	}
	puts("Record locals: pure loops, private calls and lexical shadowing pass");
	return 0;
}

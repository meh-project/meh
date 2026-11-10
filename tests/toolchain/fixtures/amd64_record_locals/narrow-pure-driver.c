#include <stdint.h>
#include <stdio.h>
extern int64_t Sum(int64_t,int64_t) __asm__("mehfn.Sum");
int main(void)
{
	for (int64_t seed=-13;seed<=13;seed++) for (int64_t count=0;count<=64;count++) {
		int64_t amount=count*(count-1)*3/2+count;
		int64_t expected=(int64_t)((uint64_t)(seed+amount)&255)+(seed-amount)+(int64_t)((double)seed+(double)count*0.25);
		if (Sum(seed,count)!=expected) { fprintf(stderr,"narrow pure: %lld/%lld\n",(long long)seed,(long long)count);return 1; }
	}
	puts("Narrow record fields: private inlining, pure loops and copies pass");
	return 0;
}

#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
struct small { bool first;int64_t number;double fraction;bool last; };
extern struct small *Narrow(struct small *,int64_t) __asm__("mehfn.Narrow");
extern struct small *Echo(struct small *,double) __asm__("mehfn.Echo");
extern int64_t Check(int64_t) __asm__("mehfn.Check");
int main(void)
{
	for (int64_t value=-257;value<=257;value++) {
		struct small p={0};
		if (Narrow(&p,value)!=&p || p.number!=(int8_t)value || p.fraction!=1.0) return 1;
		if (p.first!=(value==0) || p.last!=(value!=0) || Check(value)) return 2;
	}
	puts("Owned narrow results: signed wrapping, binary32 rounding and canonical bools pass");return 0;
}

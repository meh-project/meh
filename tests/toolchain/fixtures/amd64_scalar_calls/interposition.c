#include <stdint.h>
#include <stdio.h>
static unsigned count;
static uint64_t seen[3];
uint64_t observe(uint64_t n) __asm__("calls.Observe");
uint64_t observe(uint64_t n) { if(count<3)seen[count]=n;count++;return n*7+3; }
extern uint64_t once(uint64_t,uint64_t) __asm__("calls.Once");
extern uint64_t staging(uint64_t,uint64_t) __asm__("calls.Staging");
int main(void)
{
	if(once(17,31)!=2*(17*7+3)||count!=2||seen[0]!=17||seen[1]!=31)return 1;
	count=0;
	if(staging(17,31)!=17+31+3*(31*7+3)||count!=3||seen[0]!=31||seen[1]!=31||seen[2]!=31)return 1;
	puts("Public interposition, argument order and evaluation once passed");return 0;
}

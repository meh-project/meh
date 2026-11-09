#include <stdint.h>
#include <stdio.h>
static unsigned count;
static uint64_t seen[3];
uint64_t observe(uint64_t n) __asm__("calls.Observe");
uint64_t observe(uint64_t n) { if(count<3)seen[count]=n;count++;return n*7+3; }
extern uint64_t once(uint64_t,uint64_t) __asm__("calls.Once");
extern uint64_t staging(uint64_t,uint64_t) __asm__("calls.Staging");
static unsigned fp_count;
static double fp_seen[2];
double fp_observe(double) __asm__("calls.FPObserve");
double fp_observe(double n) { if(fp_count<2)fp_seen[fp_count]=n;fp_count++;return n+0.5; }
extern double fp_once(double,double) __asm__("calls.FPOnce");
int main(void)
{
	if(once(17,31)!=2*(17*7+3)||count!=2||seen[0]!=17||seen[1]!=31)return 1;
	count=0;
	if(staging(17,31)!=17+31+3*(31*7+3)||count!=3||seen[0]!=31||seen[1]!=31||seen[2]!=31)return 1;
	if(fp_once(17.25,31.5)!=35.5||fp_count!=2||fp_seen[0]!=17.25||fp_seen[1]!=31.5)return 1;
	puts("Public interposition, argument order and evaluation once passed");return 0;
}

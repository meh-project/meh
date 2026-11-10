#include <stdint.h>
#include <stdio.h>
#include <string.h>
extern int64_t Order(int64_t) __asm__("mehfn.Order");
extern int64_t Discard(int64_t) __asm__("mehfn.Discard");
extern int64_t Nested(int64_t) __asm__("mehfn.Nested");
extern uint64_t Word(uint64_t) __asm__("mehfn.Word");
extern double FromInt(int64_t) __asm__("mehfn.FromInt");
extern double FromWord(uint64_t) __asm__("mehfn.FromWord");
extern _Bool Flag(_Bool) __asm__("mehfn.Flag");
extern double Double(double) __asm__("mehfn.Double");
extern int64_t Defaults(void) __asm__("mehfn.Defaults");
extern int64_t Loop(int64_t) __asm__("mehfn.Loop");
int main(void)
{
	const int64_t integers[]={INT64_MIN,-19,0,7,INT64_MAX-123};
	for (unsigned i=0;i<sizeof integers/sizeof *integers;i++) {
		int64_t seed=integers[i];
		if (Order(seed)!=0 || Discard(seed)!=1234 || Nested(seed)!=seed+123 || FromInt(seed)!=(double)seed) return 1;
	}
	const uint64_t words[]={0,1,UINT64_C(0x8000000000000000),UINT64_MAX};
	for (unsigned i=0;i<sizeof words/sizeof *words;i++) if (Word(words[i])!=words[i] || FromWord(words[i])!=(double)words[i]) return 2;
	const uint64_t doubles[]={0,UINT64_C(0x8000000000000000),UINT64_C(0x3ff8000000000000),UINT64_C(0x7ff0000000000000),UINT64_C(0xfff0000000000000),UINT64_C(0x7ff8000000001234)};
	for (unsigned i=0;i<sizeof doubles/sizeof *doubles;i++) {
		double input; uint64_t actual; memcpy(&input,&doubles[i],sizeof input);
		double result=Double(input); memcpy(&actual,&result,sizeof actual);
		if (actual!=doubles[i]) return 3;
	}
	if (!Flag(1) || Flag(0) || Defaults()!=0) return 4;
	for (int64_t count=0;count<=64;count++) if (Loop(count)!=count*(count-1)/2) return 5;
	puts("Temporary records: order, discard, nested expressions, defaults and scalar bits pass");
	return 0;
}

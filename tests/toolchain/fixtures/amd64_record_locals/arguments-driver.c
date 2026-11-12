#include <stdint.h>
#include <stdio.h>
#include <string.h>

/* Direct private Meh ABI controls: plain records are transferred by pointer
 * to widened storage. Public C by-value aggregates have a separate ABI. */
struct pair { int64_t x; uint64_t y; };
struct doubles { double a,b; };
struct small { _Bool first; int64_t value; _Bool last; };
struct flags { _Bool a,b,c,d; };
#define DECL(result,name,args) extern result name args __asm__("mehfn." #name)
DECL(int64_t,Change,(struct pair *,int64_t));
DECL(int64_t,Ignore,(struct pair *));
DECL(int64_t,Combine,(struct pair *,struct pair *));
DECL(double,ReadD,(struct doubles *,double));
DECL(int64_t,Packed,(struct flags *));
DECL(int64_t,Narrow,(struct small *));
DECL(int64_t,Stack,(int64_t,int64_t,int64_t,int64_t,int64_t,int64_t,struct pair *,int64_t));
DECL(int64_t,StackCase,(int64_t));
DECL(int64_t,Copies,(int64_t));
DECL(int64_t,Multiple,(int64_t));
DECL(int64_t,Order,(int64_t));
DECL(int64_t,Projection,(int64_t));
DECL(double,Floating,(double,double,double));
int main(void)
{
	const int64_t integers[]={INT64_MIN,-65537,-32769,-32768,-1,0,1,255,32767,32768,65537,INT64_MAX};
	for (unsigned i=0;i<sizeof integers/sizeof *integers;i++) {
		int64_t value=integers[i];struct pair p={value,19},q={value,23},unused={value,31};
		if (Change(&p,23)!=(value^19^23) || Ignore(&unused)!=3 || Copies(value) || Order(value) || Projection(value)) return 1;
		struct pair left={value,19},right={23,29};
		if (Combine(&left,&right)!=(value^23^19^(29^31)) || Multiple(value)) return 6;
		int64_t expected=1^2^3^4^5^6^value^23^29;
		if (Stack(1,2,3,4,5,6,&q,29)!=expected || StackCase(value)!=expected) return 2;
		struct small s={1,(int16_t)value,0};
		if (Narrow(&s)!=(int16_t)((int16_t)value+1)) return 3;
	}
	for (unsigned mask=0;mask<16;mask++) {
		struct flags p={mask&1,(mask>>1)&1,(mask>>2)&1,(mask>>3)&1};
		if (Packed(&p)!=(int64_t)(mask^2)) return 4;
	}
	const uint64_t bits[]={0,UINT64_C(0x8000000000000000),UINT64_C(0x3fb999999999999a),UINT64_C(0x3fb999999999999b),UINT64_C(0xbff0000000000000),UINT64_C(0x7ff0000000000000),UINT64_C(0xfff0000000000000),UINT64_C(0x7ff8000000001234)};
	for (unsigned i=0;i<sizeof bits/sizeof *bits;i++) for (unsigned j=0;j<sizeof bits/sizeof *bits;j++) {
		double a,b;memcpy(&a,&bits[i],sizeof a);memcpy(&b,&bits[j],sizeof b);
		struct doubles p={a,b};double expected=(a+b)+0.25;
		double direct=ReadD(&p,0.25),nested=Floating(a,b,0.25);
		if (expected==expected ? direct!=expected || nested!=expected : direct==direct || nested==nested) return 5;
	}
	puts("Record parameters: value copies, padded and packed layouts, mixed arguments, stack arguments and C/LLVM controls passed");return 0;
}

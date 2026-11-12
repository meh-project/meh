#include <stdint.h>
#include <stdio.h>
#include <string.h>

/* The private Meh ABI stores nested plain records through child pointers. */
struct pair { int64_t x; _Bool enabled; };
struct payload { _Bool head; struct pair *pair; double weight; };
struct outer { struct payload *payload; };
#define DECL(result,name,args) extern result name args __asm__("mehfn." #name)
DECL(int64_t,Change,(struct outer *));
DECL(double,ChangedWeight,(struct outer *));
DECL(double,ReadD,(struct outer *,double));
DECL(_Bool,Equal,(struct outer *,struct outer *));
DECL(int64_t,Copies,(int64_t));
DECL(int64_t,Order,(int64_t));
DECL(double,Floating,(double));
int main(void)
{
	/* Empty private child slots represent zero values. Reading an unrelated
	 * field must not dereference the absent child during parameter copying. */
	struct payload empty={1,NULL,0.1};struct outer partial={&empty};
	if (ReadD(&partial,0.25)!=(0.1+0.25)) return 6;
	const int64_t values[]={INT64_MIN,-65537,-32769,-32768,-1,0,1,32767,32768,65537,INT64_MAX};
	for (unsigned i=0;i<sizeof values/sizeof *values;i++) {
		int64_t value=values[i];
		if (Copies(value) || Order(value)) return 1;
		for (int head=0;head<2;head++) for (int enabled=0;enabled<2;enabled++) {
			struct pair pair={(int16_t)value,enabled};struct payload payload={head,&pair,0.1};struct outer p={&payload};
			int64_t expected=(int16_t)((int16_t)value+1);
			expected^=(int64_t)!head<<16;expected^=(int64_t)!enabled<<17;
			if (Change(&p)!=expected) return 2;
		}
	}
	const uint64_t bits[]={0,UINT64_C(0x8000000000000000),UINT64_C(0x3fb999999999999a),UINT64_C(0x3fb999999999999b),UINT64_C(0xbff0000000000000),UINT64_C(0x7ff0000000000000),UINT64_C(0xfff0000000000000),UINT64_C(0x7ff8000000001234)};
	for (unsigned i=0;i<sizeof bits/sizeof *bits;i++) {
		double a;memcpy(&a,&bits[i],sizeof a);
		struct pair pair={-17,1};struct payload payload={1,&pair,a};struct outer p={&payload};
		double result=ChangedWeight(&p),expected=a*2;
		if (expected==expected ? result!=expected : result==result) return 3;
		result=Floating(a);expected=a+0.25;
		if (expected==expected ? result!=expected : result==result) return 4;
		for (unsigned j=0;j<sizeof bits/sizeof *bits;j++) {
			double b;memcpy(&b,&bits[j],sizeof b);
			struct pair left={-17,1},right={-17,1};struct payload lp={1,&left,a},rp={1,&right,b};struct outer l={&lp},r={&rp};
			_Bool equal=Equal(&l,&r);unsigned char byte;memcpy(&byte,&equal,sizeof byte);
			if (byte!=(a==b)) return 5;
		}
	}
	puts("Nested parameters: private child-pointer layouts, copies, projections, defaults, order and C/LLVM controls passed");return 0;
}

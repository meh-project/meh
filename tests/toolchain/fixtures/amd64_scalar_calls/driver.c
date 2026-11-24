#include <inttypes.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <fenv.h>
#ifdef __APPLE__
#define PREFIX "_"
#else
#define PREFIX ""
#endif
#define DECL(n) extern uint64_t n(uint64_t,uint64_t) __asm__(PREFIX "calls." #n)
DECL(Boolean); DECL(Staging); DECL(Expression); DECL(Carrier); DECL(Once); DECL(Budget);
DECL(Affine); DECL(Cancellation); DECL(SignedCancellation); DECL(Limit);
DECL(Permute); DECL(NestedPermute); DECL(TailExpression);
extern double Float(double) __asm__(PREFIX "calls.Float");
extern double Ordered(double,double) __asm__(PREFIX "calls.Ordered");
extern double FPBoundary(double) __asm__(PREFIX "calls.FPBoundary");
extern double FPOver(double) __asm__(PREFIX "calls.FPOver");
extern double FPNarrow(double) __asm__(PREFIX "calls.FPNarrow");
extern double FPConvert(double) __asm__(PREFIX "calls.FPConvert");
extern double FPUnusedFlags(double,double) __asm__(PREFIX "calls.FPUnusedFlags");
static uint64_t bits(double d) { uint64_t u; memcpy(&u,&d,sizeof u); return u; }
static double value(uint64_t u) { double d; memcpy(&d,&u,sizeof d); return d; }
static int floating_checks(void)
{
	const uint64_t inputs[]={0,UINT64_C(1)<<63,1,UINT64_C(0x000fffffffffffff),UINT64_C(0x0010000000000000),UINT64_C(0x3ff0000000000000),UINT64_C(0x7fefffffffffffff),UINT64_C(0x7ff0000000000000),UINT64_C(0xfff0000000000000),UINT64_C(0x7ff8000000001234),UINT64_C(0x7ff0000000001234)};
	const int modes[]={FE_TONEAREST,FE_DOWNWARD,FE_UPWARD,FE_TOWARDZERO};
	for(unsigned m=0;m<sizeof modes/sizeof *modes;m++) {
		if(fesetround(modes[m])) return 1;
		feclearexcept(FE_ALL_EXCEPT);
		if(FPUnusedFlags(1.25,0.0)!=2.5 || fetestexcept(FE_ALL_EXCEPT)!=FE_DIVBYZERO) return 1;
		for(unsigned x=0;x<sizeof inputs/sizeof *inputs;x++)for(unsigned y=0;y<sizeof inputs/sizeof *inputs;y++) {
			volatile double a=value(inputs[x]),b=value(inputs[y]);
			feclearexcept(FE_ALL_EXCEPT);
			volatile double product=a*b,negative=-product,difference=a-b,quotient=negative/difference,want=quotient+a;
			int flags=fetestexcept(FE_ALL_EXCEPT);
			feclearexcept(FE_ALL_EXCEPT);
			double got=Ordered(a,b); int actual=fetestexcept(FE_ALL_EXCEPT);
			if(bits(got)!=bits(want) || actual!=flags) { fprintf(stderr,"Ordered FP mode=%d x=%u y=%u bits=%"PRIx64"/%"PRIx64" flags=%x/%x\n",modes[m],x,y,bits(got),bits(want),actual,flags); return 1; }
		}
	}
	return fesetround(FE_TONEAREST);
}
enum kind { STAGING,EXPRESSION,PERMUTE,NESTED_PERMUTE,TAIL_EXPRESSION,CARRIER,ONCE,BUDGET,AFFINE,CANCEL,LIMIT };
static uint64_t reference(enum kind k,uint64_t n,uint64_t seed)
{
	switch(k) {
	case STAGING:return n+seed+3*(seed*7+3);
	case EXPRESSION:return (n+1)*3+seed*2+(n+3)*3+seed*4;
	case PERMUTE:return seed ? 12*seed+8*n+106 : 0;
	case NESTED_PERMUTE:return n+1+reference(PERMUTE,n,seed);
	case TAIL_EXPRESSION:return seed ? 12*seed+8*n+28+39*(n+(seed^5)) : 0;
	case CARRIER:return (uint64_t)((int64_t)(int8_t)n*2+(int64_t)(int8_t)seed*2);
	case ONCE:return 2*(n*7+3);
	case BUDGET:return 5*(n*3+1)+4*(seed*3+1);
	case AFFINE:return -3*n+5*seed-1;
	case CANCEL:return seed;
	case LIMIT:return 65*n+seed;
	}
	return 0;
}
#include "preserved.h"
int main(void)
{
	struct {const char *name;uint64_t (*fn)(uint64_t,uint64_t);enum kind kind;} cases[]={
	{"Staging",Staging,STAGING},{"Expression",Expression,EXPRESSION},{"Permute",Permute,PERMUTE},{"NestedPermute",NestedPermute,NESTED_PERMUTE},
	{"TailExpression",TailExpression,TAIL_EXPRESSION},
	{"Carrier",Carrier,CARRIER},{"Once",Once,ONCE},{"Budget",Budget,BUDGET},{"Affine",Affine,AFFINE},{"Cancellation",Cancellation,CANCEL},{"SignedCancellation",SignedCancellation,CANCEL},{"Limit",Limit,LIMIT}};
	const uint64_t bounds[]={0,1,127,128,255,256,INT64_MAX,UINT64_C(1)<<63,UINT64_MAX};
	for(unsigned c=0;c<sizeof cases/sizeof *cases;c++)for(unsigned n=0;n<sizeof bounds/sizeof *bounds;n++)for(unsigned s=0;s<sizeof bounds/sizeof *bounds;s++) {
	 uint64_t got=cases[c].fn(bounds[n],bounds[s]),want=reference(cases[c].kind,bounds[n],bounds[s]);
	 if(got!=want){fprintf(stderr,"%s n=%"PRIu64" seed=%"PRIu64" got=%"PRIu64" want=%"PRIu64"\n",cases[c].name,bounds[n],bounds[s],got,want);return 1;}
	}
	if(Boolean(17,17)!=1 || Boolean(17,31)!=0)return 1;
	if(Float(17.25)!=18.25)return 1;
	if(FPBoundary(1.25)!=7.5 || FPOver(1.25)!=11.25 || FPNarrow(1.25)!=2.5 || FPConvert(1.25)!=1.0)return 1;
	if(floating_checks())return 1;
	if(preserved_checks())return 1;
	puts("Scalar calls passed independent full-width and private carrier references");return 0;
}

#include <inttypes.h>
#include <stdint.h>
#include <stdio.h>
#ifdef __APPLE__
#define PREFIX "_"
#else
#define PREFIX ""
#endif
#define DECL(n) extern uint64_t n(uint64_t,uint64_t) __asm__(PREFIX "calls." #n)
DECL(Boolean); DECL(Staging); DECL(Expression); DECL(Carrier); DECL(Once); DECL(Budget);
extern double Float(double) __asm__(PREFIX "calls.Float");
enum kind { STAGING,EXPRESSION,CARRIER,ONCE,BUDGET };
static uint64_t reference(enum kind k,uint64_t n,uint64_t seed)
{
	switch(k) {
	case STAGING:return n+seed+3*(seed*7+3);
	case EXPRESSION:return (n+1)*3+seed*2+(n+3)*3+seed*4;
	case CARRIER:return (uint64_t)((int64_t)(int8_t)n*2+(int64_t)(int8_t)seed*2);
	case ONCE:return 2*(n*7+3);
	case BUDGET:return 5*(n*3+1)+4*(seed*3+1);
	}
	return 0;
}
int main(void)
{
	struct {const char *name;uint64_t (*fn)(uint64_t,uint64_t);enum kind kind;} cases[]={
	{"Staging",Staging,STAGING},{"Expression",Expression,EXPRESSION},{"Carrier",Carrier,CARRIER},{"Once",Once,ONCE},{"Budget",Budget,BUDGET}};
	const uint64_t bounds[]={0,1,127,128,255,256,INT64_MAX,UINT64_C(1)<<63,UINT64_MAX};
	for(unsigned c=0;c<sizeof cases/sizeof *cases;c++)for(unsigned n=0;n<sizeof bounds/sizeof *bounds;n++)for(unsigned s=0;s<sizeof bounds/sizeof *bounds;s++) {
	 uint64_t got=cases[c].fn(bounds[n],bounds[s]),want=reference(cases[c].kind,bounds[n],bounds[s]);
	 if(got!=want){fprintf(stderr,"%s n=%"PRIu64" seed=%"PRIu64" got=%"PRIu64" want=%"PRIu64"\n",cases[c].name,bounds[n],bounds[s],got,want);return 1;}
	}
	if(Boolean(17,17)!=1 || Boolean(17,31)!=0)return 1;
	if(Float(17.25)!=18.25)return 1;
	puts("Scalar calls passed independent full-width and private carrier references");return 0;
}

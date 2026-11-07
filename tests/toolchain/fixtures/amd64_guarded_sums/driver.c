#include <inttypes.h>
#include <stdio.h>
#include <stdint.h>
#ifdef __APPLE__
#define PREFIX "_"
#else
#define PREFIX ""
#endif
#define DECL(n) extern uint64_t n(uint64_t,uint64_t) __asm__(PREFIX "guarded." #n)
DECL(Cap); DECL(Exclusions); DECL(Affine); DECL(Unsigned); DECL(Ordering); DECL(Skipped); DECL(Shadow); DECL(Fifth); DECL(BodyStep);
enum kind {CAP,EXCLUSIONS,AFFINE,UNSIGNED,ORDERING,SKIPPED,SHADOW,FIFTH,BODYSTEP};
static uint64_t reference(enum kind k,uint64_t n,uint64_t seed)
{
	uint64_t limit=n,term=0,i=0;
	if(k!=UNSIGNED && (int64_t)n<0)limit=0;
	if(k==UNSIGNED) {
	 __uint128_t wide=limit;
	 seed+=(uint64_t)(wide*(wide-1)/2);
	 const uint64_t excluded[]={3,17,999,1001};
	 for(unsigned j=0;j<4;j++)if(limit>excluded[j])seed-=excluded[j];
	 return seed*31+limit;
	}
	for(;i<limit;i++) {
	 if(k==SKIPPED && i==1000)continue;
	 if(i==1000)break;
	 if(k==EXCLUSIONS && (i==3||i==17||i==999||i==1001))continue;
	 if((k==AFFINE||k==SHADOW) && i==17)continue;
	 if(k==FIFTH && (i==3||i==17||i==31||i==63||i==99))continue;
	 term=i+(k==AFFINE?INT64_MAX:k==SHADOW?7:0);seed+=term;
	}
	return seed*31+i+(k==SHADOW?term:0);
}
int main(void)
{
	struct {const char *name;uint64_t (*fn)(uint64_t,uint64_t);enum kind kind;} cases[]={
	{"Cap",Cap,CAP},{"Exclusions",Exclusions,EXCLUSIONS},{"Affine",Affine,AFFINE},{"Unsigned",Unsigned,UNSIGNED},{"Ordering",Ordering,ORDERING},{"Skipped",Skipped,SKIPPED},{"Shadow",Shadow,SHADOW},{"Fifth",Fifth,FIFTH},{"BodyStep",BodyStep,BODYSTEP}};
	uint64_t bounds[]={0,1,3,4,17,18,31,999,1000,1001,1002,4095,INT64_MAX,UINT64_C(1)<<63,UINT64_MAX};
	uint64_t seeds[]={0,1,INT64_MAX,UINT64_C(1)<<63,UINT64_MAX};
	for(unsigned c=0;c<sizeof cases/sizeof *cases;c++)for(unsigned b=0;b<sizeof bounds/sizeof *bounds;b++)for(unsigned s=0;s<sizeof seeds/sizeof *seeds;s++) {
	 uint64_t n=bounds[b];
#ifdef FINITE_ONLY
	 if(cases[c].kind==UNSIGNED && n>4096)continue;
#endif
	 if(cases[c].kind==SKIPPED && (int64_t)n>4096)continue;
	 uint64_t want=reference(cases[c].kind,n,seeds[s]),got=cases[c].fn(n,seeds[s]);
	 if(got!=want){fprintf(stderr,"%s n=%"PRIu64" seed=%"PRIu64" got=%"PRIu64" want=%"PRIu64"\n",cases[c].name,n,seeds[s],got,want);return 1;}
	}
	puts("Guarded affine sums passed independent loops and full-width arithmetic oracles");return 0;
}

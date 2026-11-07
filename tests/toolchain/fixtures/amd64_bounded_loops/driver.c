#include <inttypes.h>
#include <stdint.h>
#include <stdio.h>
#ifdef __APPLE__
#define PREFIX "_"
#else
#define PREFIX ""
#endif
#define DECL(name) extern uint64_t name(uint64_t,uint64_t) __asm__(PREFIX "bounded." #name)
DECL(Sum); DECL(Index); DECL(Wide); DECL(Multi); DECL(Constant); DECL(GuardOrder);
DECL(ShadowEscape); DECL(Unknown); DECL(SkippedBreak); DECL(BoundMutation); DECL(Called);
DECL(Budget); DECL(DataBudget);
DECL(Short); DECL(ShortUnsigned);
DECL(AfterUpdate);
DECL(Boundary32); DECL(Boundary64);
DECL(Mixed);

enum kind { SUM, INDEX, WIDE, MULTI, CONSTANT, ORDER, SHADOW, UNKNOWN, SKIPPED, MUTATION, CALLED, BUDGET, DATA_BUDGET, SHORT, SHORT_UNSIGNED, AFTER_UPDATE, BOUNDARY32, BOUNDARY64, MIXED };
static uint64_t reference(enum kind kind, uint64_t n, uint64_t seed)
{
	if(kind==SHORT)return seed+((int64_t)n>0?17:0);
	if(kind==SHORT_UNSIGNED)return seed+(n?17:0);
	if(kind==MIXED) {
		uint64_t i=0;
		for(;(int64_t)i<(int64_t)n;i++) { seed+=17;if(i==1)break; }
		return seed*31+i;
	}
	if(kind==BOUNDARY32 || kind==BOUNDARY64) {
		for(uint64_t i=0;i<n;i++) { if(i==2)break;seed+=i?1:(kind==BOUNDARY32?UINT64_C(4294967294):UINT64_C(4294967295)); }
		return seed;
	}
	if (kind == CONSTANT) {
		for (uint64_t i=0;i<8;i++) seed += i*i-17;
		return seed+n+8;
	}
	if (kind == BUDGET) return seed+120*6+n;
	if (kind == WIDE || kind == DATA_BUDGET) {
		unsigned repeats=kind==DATA_BUDGET?5:1;
		for(unsigned r=0;r<repeats;r++) for(uint64_t i=0;i<n;i++) {
			if(i==16)break;
			seed+=(UINT64_MAX-i)*i;
		}
		return seed;
	}
	uint64_t i=0, other=seed, value=0;
	for (; (int64_t)i<(int64_t)n; i++) {
		if(kind==AFTER_UPDATE) { seed+=i*3+1;if(i==7)break;if(i==3)continue;seed+=5;continue; }
		if(kind==UNKNOWN && (int64_t)seed<0)break;
		if(kind==SHADOW)value=i*3;
		if(kind==SUM || kind==INDEX) { if(i==3)continue;if(i==7)break; }
		if(kind==ORDER || kind==SKIPPED) { if(i==7)continue;if(i==7)break;if(kind==ORDER && i==9)break; }
		if((kind==SHADOW || kind==MUTATION || kind==CALLED) && i==7)break;
		if(kind==MULTI) {
			if(i==9)break;
			if(i==3){seed+=17;continue;}
			uint64_t term=i*i-INT64_MAX; seed+=term;other+=term*3;continue;
		}
		seed+=kind==SHADOW?value:i;
		if(kind==MUTATION)n--;
	}
	if(kind==INDEX || kind==AFTER_UPDATE)return seed*31+i;
	if(kind==MULTI)return seed+other*31;
	if(kind==ORDER)return seed+i*31;
	if(kind==SHADOW)return seed+value;
	if(kind==MUTATION)return seed+n;
	return seed;
}

int main(void)
{
	struct { const char *name; uint64_t (*fn)(uint64_t,uint64_t); enum kind kind; int bounded; } cases[]={
		{"Sum",Sum,SUM,1},{"Index",Index,INDEX,1},{"Wide",Wide,WIDE,1},
		{"Multi",Multi,MULTI,1},{"Constant",Constant,CONSTANT,1},{"GuardOrder",GuardOrder,ORDER,1},
		{"ShadowEscape",ShadowEscape,SHADOW,0},{"Unknown",Unknown,UNKNOWN,0},
		{"SkippedBreak",SkippedBreak,SKIPPED,0},{"BoundMutation",BoundMutation,MUTATION,0},
		{"Called",Called,CALLED,0},{"Budget",Budget,BUDGET,1},{"DataBudget",DataBudget,DATA_BUDGET,1},
		{"Short",Short,SHORT,1},{"ShortUnsigned",ShortUnsigned,SHORT_UNSIGNED,1},
		{"AfterUpdate",AfterUpdate,AFTER_UPDATE,1},
		{"Boundary32",Boundary32,BOUNDARY32,1},{"Boundary64",Boundary64,BOUNDARY64,1},
		{"Mixed",Mixed,MIXED,1}
	};
	const uint64_t bounds[]={0,1,2,3,4,7,8,9,10,15,16,17,31,UINT64_MAX,INT64_MAX,UINT64_C(1)<<63};
	const uint64_t seeds[]={0,1,17,INT64_MAX,UINT64_MAX,UINT64_C(1)<<63,UINT64_C(0xdeadbeef12345678)};
	for(unsigned c=0;c<sizeof cases/sizeof *cases;c++)
		for(unsigned b=0;b<sizeof bounds/sizeof *bounds;b++)
			for(unsigned s=0;s<sizeof seeds/sizeof *seeds;s++) {
				uint64_t n=bounds[b]; if(!cases[c].bounded)n%=33;
				uint64_t want=reference(cases[c].kind,n,seeds[s]), got=cases[c].fn(n,seeds[s]);
				if(got!=want) {
					fprintf(stderr,"%s n=%" PRIu64 " seed=%" PRIu64 " got=%" PRIu64 " expected=%" PRIu64 "\n",cases[c].name,n,seeds[s],got,want);
					return 1;
				}
			}
	puts("Bounded loops: independent wrapping C references passed");
	return 0;
}

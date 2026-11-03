#include <stdint.h>
#include <stdio.h>

struct pool_pair { uint64_t first,second; };
static uint64_t value,pool;
static unsigned kind,calls,bad,auxiliary;
void pool_class_drop(uint64_t object) { (void)object; }
void pool_list_drop(uint64_t object) { (void)object; }
struct pool_pair pool_register(uint64_t owner,uint64_t object,uint64_t storage,uintptr_t callback)
{
	uintptr_t expected=auxiliary==1?(uintptr_t)pool_class_drop:auxiliary==2?(uintptr_t)pool_list_drop:0;
	if(owner!=pool || object!=value || storage!=kind || callback!=expected || calls++)bad=1;
	return (struct pool_pair){UINT64_MAX,UINT64_MAX};
}
#define DECL(n,p) extern struct pool_pair pool_value_##n##_##p(uint64_t,uint64_t,uint64_t,uint64_t)
#define ROW(n) DECL(n,0);DECL(n,1);DECL(n,2);DECL(n,3);DECL(n,4);DECL(n,5)
ROW(0);ROW(1);ROW(2);ROW(3);ROW(4);ROW(5);ROW(6);ROW(7);ROW(8);ROW(9);ROW(10);ROW(11);
int check_pool_values(void)
{
#define FUNCTIONS(n) {pool_value_##n##_0,pool_value_##n##_1,pool_value_##n##_2,pool_value_##n##_3,pool_value_##n##_4,pool_value_##n##_5}
	struct pool_pair (*probes[12][6])(uint64_t,uint64_t,uint64_t,uint64_t)={FUNCTIONS(0),FUNCTIONS(1),FUNCTIONS(2),FUNCTIONS(3),FUNCTIONS(4),FUNCTIONS(5),FUNCTIONS(6),FUNCTIONS(7),FUNCTIONS(8),FUNCTIONS(9),FUNCTIONS(10),FUNCTIONS(11)};
	const unsigned kinds[]={1,2,5,2,2,2,2,3,4,2,2,0};
	const uint64_t values[]={0,1,UINT64_MAX,UINT64_C(0x8000000000000000)};
	const uint64_t outer=UINT64_C(0x123456789abcdef0),inner=UINT64_C(0xfedcba9876543210);
	for(unsigned index=0;index<12;index++)for(unsigned policy=0;policy<6;policy++)for(unsigned a=0;a<4;a++)for(unsigned b=0;b<4;b++) {
		value=values[a];pool=policy==1?outer:inner;kind=kinds[index];auxiliary=index==0?1:index>=3&&index<=6?2:0;calls=bad=0;
		struct pool_pair result=probes[index][policy](value,values[b],outer,inner);
		unsigned wanted=kind&&policy!=3&&policy!=5;
		if(result.first!=value || result.second!=values[b] || calls!=wanted || bad) { fprintf(stderr,"pool value type %u policy %u inputs %u/%u failed\n",index,policy,a,b);return 1; }
	}
	return 0;
}

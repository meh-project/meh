#include <stdint.h>
#include <stdio.h>
#include <string.h>

extern void lifetime_retain_watch(void (*)(uint64_t,uint64_t));
extern void ownership_copy_watch(void (*)(uint64_t,uint64_t,uint64_t));
extern void owner_release_watch(void (*)(uint64_t,uint64_t));
extern uint64_t field_class_dealloc(uint64_t) __asm__("_release_family_dealloc_Class");
#define FIELD(p,n) extern void field_read_##p##_##n(uint64_t *,uint64_t *)
#define ROW(p) FIELD(p,0);FIELD(p,1);FIELD(p,2);FIELD(p,3);FIELD(p,4);FIELD(p,5);FIELD(p,6);FIELD(p,7);FIELD(p,8);FIELD(p,9);FIELD(p,10);FIELD(p,11);FIELD(p,12);FIELD(p,13);FIELD(p,14);FIELD(p,15);FIELD(p,16);FIELD(p,17)
ROW(0);ROW(1);ROW(2);FIELD(1,18);FIELD(1,19);FIELD(2,18);FIELD(2,19);
#define FUNCTIONS(p) field_read_##p##_0,field_read_##p##_1,field_read_##p##_2,field_read_##p##_3,field_read_##p##_4,field_read_##p##_5,field_read_##p##_6,field_read_##p##_7,field_read_##p##_8,field_read_##p##_9,field_read_##p##_10,field_read_##p##_11,field_read_##p##_12,field_read_##p##_13,field_read_##p##_14,field_read_##p##_15,field_read_##p##_16,field_read_##p##_17
struct field_pair { uint64_t first,second; };
struct field_event { uint64_t kind,value,home[3],object[4]; };
static struct field_event actual[2],expected[2];
static unsigned actual_count,expected_count,bad_context;
static const uint64_t *scratch;
static uint64_t *parent;
void field_scratch_home(const uint64_t *home) { scratch=home; }
static void observe(uint64_t kind,uint64_t value)
{
	if(actual_count<2) { actual[actual_count].kind=kind;actual[actual_count].value=value;memcpy(actual[actual_count].home,scratch,sizeof actual[actual_count].home);memcpy(actual[actual_count].object,parent,sizeof actual[actual_count].object); }
	actual_count++;
	__asm__ volatile("fmov d0, xzr" ::: "v0");
}
static void observe_copy(uint64_t kind,uint64_t value,uint64_t context) { if(kind==12&&context)bad_context=1;observe(kind,value); }
static void destroy_parent(uint64_t value,uint64_t callback)
{
	if(callback!=(uintptr_t)field_class_dealloc)bad_context=1;
	observe(21,value);for(unsigned word=0;word<4;word++)parent[word]=UINT64_MAX;
}
struct field_pair destroy_field_record(uint64_t) __asm__("_release_family_dealloc_FieldRecord");
struct field_pair destroy_field_record(uint64_t value)
{
	observe(20,value);for(unsigned word=0;word<4;word++)parent[word]=UINT64_MAX;
	return (struct field_pair){UINT64_MAX,UINT64_MAX};
}
static void expect(uint64_t kind,uint64_t value,const uint64_t *home,const uint64_t *object)
{
	expected[expected_count].kind=kind;expected[expected_count].value=value;memcpy(expected[expected_count].home,home,sizeof expected[expected_count].home);memcpy(expected[expected_count].object,object,sizeof expected[expected_count].object);expected_count++;
}
static uint64_t scalar(unsigned kind,uint64_t input)
{
	static const unsigned widths[]={64,8,8,16,32,8,16,32,64};unsigned width=widths[kind];
	uint64_t result=input;if(width<64)result&=UINT64_MAX>>(64-width);
	if(kind==1)return result!=0;
	if(kind>=2&&kind<=4&&(result&(UINT64_C(1)<<(width-1))))result|=UINT64_MAX<<width;
	return result;
}
int check_field_reads(void)
{
	typedef void(*probe)(uint64_t *,uint64_t *);
	probe probes[3][20]={{FUNCTIONS(0),0,0},{FUNCTIONS(1),field_read_1_18,field_read_1_19},{FUNCTIONS(2),field_read_2_18,field_read_2_19}};
	uint64_t values[]={0,1,UINT64_MAX,UINT64_C(0x8000000000000000),128,32768,UINT64_C(0x80000000),UINT64_C(0x6ab347e192f508cd)};
	lifetime_retain_watch(observe);ownership_copy_watch(observe_copy);owner_release_watch(destroy_parent);
	for(unsigned owner=0;owner<3;owner++)for(unsigned kind=0;kind<(owner?20u:18u);kind++)for(unsigned input=0;input<8;input++) {
		uint64_t object[]={UINT64_C(0xbcbcbcbcbcbcbc00),values[input],values[(input+1)%8],37},result[]={0,UINT64_C(0x123456789abcdef0)};
		uint64_t wanted[2]={kind<9?scalar(kind,object[1]):object[1],result[1]},home[]={(uintptr_t)object,19,21};parent=object;
		actual_count=expected_count=bad_context=0;memset(actual,0,sizeof actual);memset(expected,0,sizeof expected);
		if(kind==17)wanted[1]=object[2];
		if(owner) {
			if(kind>=11) {
				static const unsigned kinds[]={7,6,8,9,10,11,6,11,12};uint64_t value=kind>=18?(uintptr_t)object:object[1];
				expect(kinds[kind-11],value,home,object);
				if(kind==16||kind>=18)wanted[0]=value^UINT64_C(0xa51c87603de294bf);
			}
			home[1]=wanted[0];if(kind==17)home[2]=wanted[1];expect(owner==1?21:20,(uintptr_t)object,home,object);
		}
		probes[owner][kind](object,result);
		if(memcmp(result,wanted,sizeof wanted)||actual_count!=expected_count||memcmp(actual,expected,sizeof actual)||bad_context) { fprintf(stderr,"field read owner %u kind %u input %u failed (events %u/%u)\n",owner,kind,input,actual_count,expected_count);return 1; }
	}
	lifetime_retain_watch(0);ownership_copy_watch(0);owner_release_watch(0);return 0;
}

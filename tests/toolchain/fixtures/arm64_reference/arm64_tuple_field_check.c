#include <stdint.h>
#include <stdio.h>
#include <string.h>

struct pair { uint64_t first,second; };
extern void lifetime_retain_watch(void (*)(uint64_t,uint64_t));
extern void initial_release_watch(void (*)(uint64_t));
extern void owner_release_watch(void (*)(uint64_t,uint64_t));
#define STORE(t,n) extern void tuple_field_store_##t##_##n(uint64_t *,uint64_t,uint64_t)
#define ROW(t) STORE(t,0);STORE(t,1);STORE(t,2);STORE(t,3);STORE(t,4);STORE(t,5)
ROW(0);ROW(1);
#define READ(t) extern struct pair tuple_field_read_##t##_0(uint64_t *); extern uint64_t tuple_field_read_##t##_1(uint64_t *),tuple_field_read_##t##_2(uint64_t *),tuple_field_read_##t##_3(uint64_t *),tuple_field_read_##t##_4(uint64_t *); extern void tuple_field_release_##t(uint64_t *)
READ(0);READ(1);
struct event { uint64_t kind,value,object[9]; };
static struct event actual[8],expected[8];
static unsigned count,wanted,bad_context;
static uint64_t *object;
static void observe(uint64_t kind,uint64_t value)
{
	if(count<8) { actual[count].kind=kind;actual[count].value=value;memcpy(actual[count].object,object,sizeof actual[count].object); }
	count++;
	__asm__ volatile("mov x9, #-1\nmov x10, #-1\nmov x11, #-1" ::: "x9","x10","x11");
}
static void retain(uint64_t kind,uint64_t value) { observe(kind,value); }
static void release_string(uint64_t value) { observe(1,value); }
static void release_reference(uint64_t value,uint64_t callback) { (void)callback;observe(2,value); }
struct pair tuple_copy_record(uint64_t) __asm__("_copy_owner_TFieldRecord");
struct pair tuple_copy_record(uint64_t value) { observe(11,value);return (struct pair){value^UINT64_C(0xa51c87603de294bf),UINT64_MAX}; }
struct pair tuple_copy_record_tsan(uint64_t,uint64_t) __asm__("_copy_owner_TFieldRecord_tsan");
struct pair tuple_copy_record_tsan(uint64_t value,uint64_t context) { if(context)bad_context=1;observe(12,value);return (struct pair){value^UINT64_C(0xa51c87603de294bf),UINT64_MAX}; }
struct pair tuple_release_record(uint64_t) __asm__("_release_family_dealloc_TFieldRecord");
struct pair tuple_release_record(uint64_t value) { observe(3,value);return (struct pair){UINT64_MAX,UINT64_MAX}; }
static void expect(uint64_t kind,uint64_t value,const uint64_t *state)
{
	expected[wanted].kind=kind;expected[wanted].value=value;memcpy(expected[wanted].object,state,sizeof expected[wanted].object);wanted++;
}
static void reset(uint64_t *target) { object=target;count=wanted=bad_context=0;memset(actual,0,sizeof actual);memset(expected,0,sizeof expected); }
static void expect_release(const uint64_t *state)
{
	uint64_t cleared[9];memcpy(cleared,state,sizeof cleared);
	cleared[2]=0;expect(1,state[2],cleared);
	cleared[3]=0;expect(2,state[3],cleared);
	cleared[4]=cleared[5]=0;if(state[4]&&state[5])expect(2,state[4],cleared);
	cleared[6]=0;expect(3,state[6],cleared);
}
int check_tuple_fields(void)
{
	typedef void(*store)(uint64_t *,uint64_t,uint64_t);
	store stores[2][6]={{tuple_field_store_0_0,tuple_field_store_0_1,tuple_field_store_0_2,tuple_field_store_0_3,tuple_field_store_0_4,tuple_field_store_0_5},{tuple_field_store_1_0,tuple_field_store_1_1,tuple_field_store_1_2,tuple_field_store_1_3,tuple_field_store_1_4,tuple_field_store_1_5}};
	struct pair(*reads[2])(uint64_t *)={tuple_field_read_0_0,tuple_field_read_1_0};
	uint64_t(*wide_reads[2][4])(uint64_t *)={{tuple_field_read_0_1,tuple_field_read_0_2,tuple_field_read_0_3,tuple_field_read_0_4},{tuple_field_read_1_1,tuple_field_read_1_2,tuple_field_read_1_3,tuple_field_read_1_4}};
	void(*releases[2])(uint64_t *)={tuple_field_release_0,tuple_field_release_1};
	uint64_t values[]={0,1,UINT64_MAX,UINT64_C(0x83a55b2746d9f180)},callback=37;
	lifetime_retain_watch(retain);initial_release_watch(release_string);owner_release_watch(release_reference);
	for(unsigned tsan=0;tsan<2;tsan++)for(unsigned mode=0;mode<6;mode++)for(unsigned input=0;input<4;input++)for(unsigned overlap=0;overlap<3;overlap++) {
		uint64_t target[]={13,values[input],values[(input+1)%4],29,values[(input+2)%4],(uintptr_t)&callback,values[(input+3)%4],41,43},after[9];
		uint64_t source[]={values[(input+1)%4],59,values[input],values[(input+2)%4],67,values[(input+3)%4],71};memcpy(after,target,sizeof after);reset(target);
		uint64_t first=values[input],second=values[(input+1)%4];
		if(mode<4) {
			if(!overlap) { first=values[(input+2)%4];second=values[(input+3)%4]; }
			else if(overlap==2) { first=target[2];second=target[1]; }
			if(mode&1)expect(7,first,target);if(mode&2)expect(7,second,target);
			after[1]=first;after[2]=second;
			if(mode&1)expect(1,target[1],after);if(mode&2)expect(1,target[2],after);
		} else {
			const uint64_t *from=source;if(overlap)from=target+(overlap-1);first=(uintptr_t)from;
			if(mode==4) { for(unsigned word=0;word<3;word++)after[1+word]=overlap?after[overlap-1+word]:source[word]; }
			else {
				uint64_t secured[7];memcpy(secured,from,sizeof secured);
				expect(7,secured[1],target);expect(6,secured[2],target);expect(6,secured[3],target);expect(tsan?12:11,secured[5],target);
				secured[5]^=UINT64_C(0xa51c87603de294bf);expect_release(target);memcpy(after+1,secured,sizeof secured);
			}
		}
		stores[tsan][mode](target,first,second);
		if(memcmp(target,after,sizeof after)||count!=wanted||memcmp(actual,expected,sizeof actual)||bad_context) { fprintf(stderr,"tuple field store %u tsan %u input %u overlap %u failed (events %u/%u)\n",mode,tsan,input,overlap,count,wanted);return 1; }
	}
	for(unsigned tsan=0;tsan<2;tsan++)for(unsigned input=0;input<4;input++) {
		uint64_t target[]={13,values[input],values[(input+1)%4],29,values[(input+2)%4],(uintptr_t)&callback,values[(input+3)%4],41,43},before[9];memcpy(before,target,sizeof before);reset(target);
		struct pair pair=reads[tsan](target);if(pair.first!=target[1]||pair.second!=target[2])return 1;
		uint64_t offsets[]={8,4095,4096,UINT64_C(4294967296)};
		for(unsigned at=0;at<4;at++)if(wide_reads[tsan][at](target)!=(uintptr_t)target+offsets[at])return 1;
		expect_release(target);releases[tsan](target);
		before[2]=before[3]=before[4]=before[5]=before[6]=0;
		if(count!=wanted||memcmp(actual,expected,sizeof actual)||memcmp(target,before,sizeof before)) { fprintf(stderr,"tuple field recursive release tsan %u input %u failed\n",tsan,input);return 1; }
	}
	lifetime_retain_watch(0);initial_release_watch(0);owner_release_watch(0);return 0;
}

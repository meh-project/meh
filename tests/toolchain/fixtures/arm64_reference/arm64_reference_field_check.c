#include <stdint.h>
#include <stdio.h>
#include <string.h>

extern void lifetime_call_watch(void (*)(uint64_t,uint64_t,uint64_t));
extern void initial_release_watch(void (*)(uint64_t));
extern void owner_release_watch(void (*)(uint64_t,uint64_t));
extern uint64_t reference_field_class_dealloc(uint64_t) __asm__("_release_family_dealloc_Class");
struct pair { uint64_t first,second; };
struct event { uint64_t kind,value,callback,object[4]; };
static struct event actual[2],expected[2];
static unsigned count,wanted,bad_context;
static uint64_t *object;
static void observe(uint64_t kind,uint64_t value,uint64_t callback)
{
	if(count<2) { actual[count].kind=kind;actual[count].value=value;actual[count].callback=callback;memcpy(actual[count].object,object,sizeof actual[count].object); }
	count++;
	__asm__ volatile("mov x9, #-1\nmov x10, #-1\nmov x11, #-1" ::: "x9","x10","x11");
}
static void release_string(uint64_t value) { observe(1,value,0); }
static void release_owner(uint64_t value,uint64_t callback) { observe(20,value,callback); }
struct pair reference_field_copy(uint64_t) __asm__("_copy_owner_RFieldRecord");
struct pair reference_field_copy(uint64_t value) { observe(11,value,0);return (struct pair){value^UINT64_C(0xa51c87603de294bf),UINT64_MAX}; }
struct pair reference_field_copy_tsan(uint64_t,uint64_t) __asm__("_copy_owner_RFieldRecord_tsan");
struct pair reference_field_copy_tsan(uint64_t value,uint64_t context) { if(context)bad_context=1;observe(12,value,0);return (struct pair){value^UINT64_C(0xa51c87603de294bf),UINT64_MAX}; }
struct pair reference_field_dealloc(uint64_t) __asm__("_release_family_dealloc_RFieldRecord");
struct pair reference_field_dealloc(uint64_t value) { observe(21,value,0);return (struct pair){UINT64_MAX,UINT64_MAX}; }
static void expect(uint64_t kind,uint64_t value,uint64_t callback,const uint64_t *state)
{
	expected[wanted].kind=kind;expected[wanted].value=value;expected[wanted].callback=callback;memcpy(expected[wanted].object,state,sizeof expected[wanted].object);wanted++;
}
#define DECLARE(t,p,k,o,r) extern void reference_field_##t##_##p##_##k##_##o##_##r(uint64_t *,uint64_t,uint64_t)
#define OWN(t,p,k,o) DECLARE(t,p,k,o,0); DECLARE(t,p,k,o,1)
#define KIND(t,p,k) OWN(t,p,k,0); OWN(t,p,k,1)
#define POLICY(t,p) KIND(t,p,0);KIND(t,p,1);KIND(t,p,2);KIND(t,p,3);KIND(t,p,4);KIND(t,p,5);KIND(t,p,6);KIND(t,p,7)
#define TSAN(t) POLICY(t,0);POLICY(t,1);POLICY(t,2)
TSAN(0);TSAN(1);
#define FOWN(t,p,k,o) {reference_field_##t##_##p##_##k##_##o##_0,reference_field_##t##_##p##_##k##_##o##_1}
#define FKIND(t,p,k) {FOWN(t,p,k,0),FOWN(t,p,k,1)}
#define FPOLICY(t,p) {FKIND(t,p,0),FKIND(t,p,1),FKIND(t,p,2),FKIND(t,p,3),FKIND(t,p,4),FKIND(t,p,5),FKIND(t,p,6),FKIND(t,p,7)}
#define FTSAN(t) {FPOLICY(t,0),FPOLICY(t,1),FPOLICY(t,2)}
int check_reference_fields(void)
{
	typedef void(*probe)(uint64_t *,uint64_t,uint64_t);
	probe probes[2][3][8][2][2]={FTSAN(0),FTSAN(1)};
	uint64_t values[]={0,1,UINT64_MAX,UINT64_C(0x823fa51dc9067be4)},callback=71;
	lifetime_call_watch(observe);initial_release_watch(release_string);owner_release_watch(release_owner);
	for(unsigned tsan=0;tsan<2;tsan++)for(unsigned policy=0;policy<3;policy++)for(unsigned kind=0;kind<8;kind++)for(unsigned owned=0;owned<2;owned++)for(unsigned releasable=0;releasable<2;releasable++)for(unsigned input=0;input<4;input++)for(unsigned self=0;self<2;self++) {
		uint64_t target[]={13,values[input],input%3?(uintptr_t)&callback:0,19},after[4];if(!target[1])target[2]=1;
		uint64_t value=values[(input+1)%4],table=values[(input+2)%4];if(self) { value=target[1];table=target[2]; }
		memcpy(after,target,sizeof after);object=target;count=wanted=bad_context=0;memset(actual,0,sizeof actual);memset(expected,0,sizeof expected);
		unsigned automatic=policy==0,cell=policy==2&&kind!=7;
		unsigned acquire=!owned&&kind!=7;if(kind==1||kind==6)acquire&=automatic||cell;if(kind==6)acquire&=releasable;
		if(acquire) { static const uint64_t kinds[]={7,6,8,9,10,11,6,0};expect(kinds[kind]+(kind==5&&tsan),value,0,target); }
		after[1]=value;if(kind==5&&acquire)after[1]^=UINT64_C(0xa51c87603de294bf);if(kind==6)after[2]=table;
		unsigned release=automatic||cell;if(kind==5)release=automatic;if(kind==1||(kind>=2&&kind<=4)||kind==6)release&=releasable;
		if(release) {
			uint64_t release_kind=1,cb=0;
			if(kind==1) { release_kind=20;cb=(uintptr_t)reference_field_class_dealloc; }
			if(kind==2)release_kind=5;if(kind==3)release_kind=3;if(kind==4)release_kind=2;if(kind==5)release_kind=21;
			if(kind==6) { release_kind=20;cb=callback;if(!target[1]||!target[2])release=0; }
			if(release)expect(release_kind,target[1],cb,after);
		}
		probes[tsan][policy][kind][owned][releasable](target,value,table);
		if(count!=wanted||memcmp(actual,expected,sizeof actual)||memcmp(target,after,sizeof after)||bad_context) { fprintf(stderr,"reference field kind %u policy %u tsan %u owned %u releasable %u input %u self %u failed (%u/%u events)\n",kind,policy,tsan,owned,releasable,input,self,count,wanted);return 1; }
	}
	lifetime_call_watch(0);initial_release_watch(0);owner_release_watch(0);return 0;
}

#include <stdint.h>
#include <stdio.h>
#include <string.h>

extern void owner_release_watch(void (*)(uint64_t,uint64_t));
extern void lifetime_call_watch(void (*)(uint64_t,uint64_t,uint64_t));
extern uint64_t weak_field_class_dealloc(uint64_t) __asm__("_release_family_dealloc_Class");
struct pair { uint64_t first,second; };
static uint64_t *parent;
static unsigned stores,releases,bad;
static uint64_t stored,old;
static void unexpected(uint64_t kind,uint64_t value,uint64_t callback) { (void)kind;(void)value;(void)callback;bad=1; }
struct pair weak_store(uint64_t *,uint64_t) __asm__("_mehfn.weakStore");
struct pair weak_store(uint64_t *slot,uint64_t value)
{
	stores++;if(slot!=parent+1)bad=1;old=*slot;stored=value;*slot=value;
	return (struct pair){UINT64_MAX,UINT64_MAX};
}
static void release(uint64_t value,uint64_t callback)
{
	releases++;if(value!=stored||parent[1]!=stored||callback!=(uintptr_t)weak_field_class_dealloc)bad=1;
	parent[1]=0;
}
#define DECLARE(t,m,s,d) extern void weak_field_##t##_##m##_##s##_##d(uint64_t *,uint64_t)
#define SOURCE(t,m,s) DECLARE(t,m,s,0);DECLARE(t,m,s,1)
#define MANUAL(t,m) SOURCE(t,m,0);SOURCE(t,m,1);SOURCE(t,m,2)
MANUAL(0,0);MANUAL(0,1);MANUAL(1,0);MANUAL(1,1);
#define FSOURCE(t,m,s) {weak_field_##t##_##m##_##s##_0,weak_field_##t##_##m##_##s##_1}
#define FMANUAL(t,m) {FSOURCE(t,m,0),FSOURCE(t,m,1),FSOURCE(t,m,2)}
int check_weak_fields(void)
{
	void(*probes[2][2][3][2])(uint64_t *,uint64_t)={{FMANUAL(0,0),FMANUAL(0,1)},{FMANUAL(1,0),FMANUAL(1,1)}};
	uint64_t values[]={0,1,UINT64_MAX,UINT64_C(0x83a9c2417fd560be)};
	owner_release_watch(release);lifetime_call_watch(unexpected);
	for(unsigned tsan=0;tsan<2;tsan++)for(unsigned manual=0;manual<2;manual++)for(unsigned source=0;source<3;source++)for(unsigned depth=0;depth<2;depth++)for(unsigned input=0;input<4;input++) {
		uint64_t object[]={17,values[(input+1)%4],23},value=source==2?0:values[input];parent=object;stores=releases=bad=0;stored=old=0;
		unsigned owned=!manual&&source==1;probes[tsan][manual][source][depth](object,value);
		if(stores!=1||releases!=owned||stored!=value||old!=values[(input+1)%4]||object[0]!=17||object[1]!=(owned?0:value)||object[2]!=23||bad) { fprintf(stderr,"weak field tsan %u manual %u source %u depth %u input %u failed\n",tsan,manual,source,depth,input);return 1; }
	}
	owner_release_watch(0);lifetime_call_watch(0);return 0;
}

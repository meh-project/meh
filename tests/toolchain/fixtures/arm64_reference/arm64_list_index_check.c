#include <stdint.h>
#include <stdio.h>
#include <setjmp.h>
#include <limits.h>

struct index_result { uint64_t *items;int64_t index;uint64_t *descriptor; };
static uint64_t *frame,*descriptor,*replacement;
static int64_t offset;
static unsigned policy,change,receivers,holds,registrations,indices,bounds,bad;
static jmp_buf bounds_jump;
void index_home(uint64_t *home) { frame=home; }
uint64_t *index_receiver(void) { receivers++;if(holds||registrations||indices)bad=1;return (uint64_t *)(uintptr_t)frame[2]; }
void index_hold(uint64_t *value) { holds++;if(receivers!=1||indices||value!=descriptor||frame[16]!=(uintptr_t)descriptor)bad=1; }
void index_register(void) { registrations++;if(holds!=1||indices||frame[9]!=(uintptr_t)descriptor)bad=1; }
int64_t index_value(void)
{
	indices++;
	if(receivers!=1||holds!=(policy>0&&policy!=2)||registrations!=(policy==3))bad=1;
	if(descriptor&&change)descriptor[3]=(uintptr_t)replacement;
	return offset;
}
void index_bounds(uint64_t *,int64_t) __asm__("_mehfn.listBounds") __attribute__((noreturn));
void index_bounds(uint64_t *actual,int64_t index) { bounds++;if(actual!=descriptor||index!=offset)bad=1;longjmp(bounds_jump,1); }
#define DECL(p,b) extern void index_##p##_##b(uint64_t *,int64_t,struct index_result *)
#define ROW(p) DECL(p,false);DECL(p,true)
ROW(0);ROW(1);ROW(2);ROW(3);ROW(4);
#define PAIR(p) {index_##p##_false,index_##p##_true}
int check_list_indices(void)
{
	void (*probes[5][2])(uint64_t *,int64_t,struct index_result *)={PAIR(0),PAIR(1),PAIR(2),PAIR(3),PAIR(4)};
	const int64_t offsets[]={0,2,-1,3,INT64_MAX,INT64_MIN,0,0};
	for(policy=0;policy<5;policy++)for(unsigned enabled=0;enabled<2;enabled++)for(unsigned test=0;test<8;test++)for(change=0;change<2;change++) {
		uint64_t old_items[3]={11,13,17},new_items[3]={19,23,29};
		uint64_t object[4]={0,test==6?0:3,3,(uintptr_t)old_items};
		descriptor=test==7?0:object;replacement=new_items;offset=offsets[test];
		receivers=holds=registrations=indices=bounds=bad=0;
		const unsigned valid=test<2;
		if(setjmp(bounds_jump)==0) {
			struct index_result result={0};
			probes[policy][enabled](descriptor,offset,&result);
			if(!valid||bounds||result.items!=(change?new_items:old_items)||result.index!=offset||result.descriptor!=descriptor)bad=1;
		} else if(valid||bounds!=1)bad=1;
		if(bad||receivers!=1||indices!=1||holds!=(policy>0&&policy!=2)||registrations!=(policy==3)) {
			fprintf(stderr,"list index policy %u sanitizer %u case %u replacement %u failed\n",policy,enabled,test,change);return 1;
		}
	}
	return 0;
}

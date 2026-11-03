#include <stdint.h>
#include <stdio.h>
#include <string.h>

static uint64_t source[4],output[4],input[5],copied[3],pairs[5][2],boxes[3][2];
static uint64_t seed,first,count;
static unsigned mode,bad,alloc_calls,list_calls,copy_calls,retain_calls,box_calls;
static uint64_t pattern(unsigned index) { return seed^(UINT64_C(0xa41cb97e582d063f)*index); }
static void clobber(void) { __asm__ volatile("mov x9, #-1\nmov x10, #-1\nmov x11, #-1\nmov x12, #-1\nmov x13, #-1\nmov x14, #-1" ::: "x9","x10","x11","x12","x13","x14"); }
static unsigned retain_kind(void) { return mode==11||mode==21?1:mode==13||mode==20?2:mode==19?3:mode==12?4:0; }
static uint64_t expected(unsigned index)
{
	if(mode==15)return (uintptr_t)boxes[index];
	return pattern((unsigned)first+index)+(mode==14?256:0);
}
static void prefix(unsigned length)
{
	if(length>count||length>3) { bad=1;return; }
	for(unsigned index=0;index<length;index++)if(copied[index]!=expected(index))bad=1;
}
void *slice_alloc(uint64_t size)
{
	if(size!=count*8||alloc_calls++||list_calls)bad=1;clobber();return size?copied:NULL;
}
void *slice_list(uint64_t length,uint64_t *items)
{
	if(length!=count||items!=(count?copied:NULL)||list_calls++||alloc_calls!=1)bad=1;
	output[1]=output[2]=length;output[3]=(uintptr_t)items;clobber();return output;
}
uint64_t slice_record_copy(uint64_t value)
{
	unsigned index=copy_calls++;prefix(index);
	if(mode!=14||index>=count||value!=pattern((unsigned)first+index))bad=1;clobber();return value+256;
}
struct slice_pair { uint64_t first,second; };
struct slice_pair slice_iface_retain(uint64_t a,uint64_t b)
{
	unsigned index=retain_calls++;prefix(index);
	if(mode!=15||index>=count||a!=pattern((unsigned)first+index)||b!=first+index+31||box_calls!=index)bad=1;
	clobber();return (struct slice_pair){UINT64_MAX,UINT64_MAX};
}
void *slice_iface_box(uint64_t a,uint64_t b)
{
	unsigned index=box_calls++;prefix(index);
	if(mode!=15||index>=count||a!=pattern((unsigned)first+index)||b!=first+index+31||retain_calls!=index+1)bad=1;
	if(index>=3)return NULL;boxes[index][0]=a;boxes[index][1]=b;clobber();return boxes[index];
}
static uint64_t retain(unsigned kind,uint64_t value)
{
	unsigned index=retain_calls++;prefix(index+1);
	if(kind!=retain_kind()||index>=count||value!=pattern((unsigned)first+index))bad=1;
	clobber();return UINT64_MAX;
}
#define RETAIN(n) uint64_t slice_retain##n(uint64_t value) { return retain(n,value); }
RETAIN(1) RETAIN(2) RETAIN(3) RETAIN(4)
#define DECL(n) extern uint64_t *slice_copy_##n##_false(uint64_t *,uint64_t,uint64_t),*slice_copy_##n##_true(uint64_t *,uint64_t,uint64_t)
DECL(0);DECL(1);DECL(2);DECL(3);DECL(4);DECL(6);DECL(7);DECL(8);DECL(9);DECL(10);DECL(11);DECL(12);DECL(13);DECL(14);DECL(15);DECL(16);DECL(17);DECL(18);DECL(19);DECL(20);DECL(21);
int check_slice_copies(void)
{
#define ROW(n) {slice_copy_##n##_false,slice_copy_##n##_true}
	uint64_t *(*probes[22][2])(uint64_t *,uint64_t,uint64_t)={ROW(0),ROW(1),ROW(2),ROW(3),ROW(4),{NULL,NULL},ROW(6),ROW(7),ROW(8),ROW(9),ROW(10),ROW(11),ROW(12),ROW(13),ROW(14),ROW(15),ROW(16),ROW(17),ROW(18),ROW(19),ROW(20),ROW(21)};
	const uint64_t values[]={0,1,UINT64_MAX,UINT64_C(0x8000000000000000)},counts[]={0,1,3};
	for(mode=0;mode<22;mode++) {
		if(mode==5)continue;
		for(unsigned enabled=0;enabled<2;enabled++)for(first=0;first<3;first++)for(unsigned length=0;length<3;length++)for(unsigned value=0;value<4;value++) {
			seed=values[value];count=counts[length];bad=alloc_calls=list_calls=copy_calls=retain_calls=box_calls=0;
			memset(copied,0xa5,sizeof copied);memset(output,0,sizeof output);memset(boxes,0xcc,sizeof boxes);
			for(unsigned index=0;index<5;index++) { pairs[index][0]=pattern(index);pairs[index][1]=index+31;input[index]=mode==15?(uintptr_t)pairs[index]:pattern(index); }
			source[0]=17;source[1]=source[2]=5;source[3]=(uintptr_t)input;
			uint64_t *result=probes[mode][enabled](count?source:NULL,first,count);prefix((unsigned)count);
			if(result!=output||output[1]!=count||output[2]!=count||output[3]!=(count?(uintptr_t)copied:0)||alloc_calls!=1||list_calls!=1||copy_calls!=(mode==14?count:0)||retain_calls!=((retain_kind()||mode==15)?count:0)||box_calls!=(mode==15?count:0))bad=1;
			for(unsigned index=0;index<5;index++)if(pairs[index][0]!=pattern(index)||pairs[index][1]!=index+31||input[index]!=(mode==15?(uintptr_t)pairs[index]:pattern(index)))bad=1;
			for(unsigned index=(unsigned)count;index<3;index++)if(copied[index]!=UINT64_C(0xa5a5a5a5a5a5a5a5))bad=1;
			if(mode==15)for(unsigned index=0;index<count;index++)if(boxes[index][0]!=pattern((unsigned)first+index)||boxes[index][1]!=first+index+31)bad=1;
			if(bad) { fprintf(stderr,"slice copy type %u sanitizer %u start %llu count %llu value %u failed\n",mode,enabled,(unsigned long long)first,(unsigned long long)count,value);return 1; }
		}
	}
	return 0;
}

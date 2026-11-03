#include <stdint.h>
#include <stdio.h>
#include <string.h>

static unsigned context,owned,manual,event_count,events[7],bad;
static uint64_t expected[2],next_box[2],old_boxes[3][2],items[3][3],*descriptor,*old_box;
static void event(unsigned kind) { if(event_count<7)events[event_count]=kind;else bad=1;event_count++; }
struct ilist_pair { uint64_t first,second; };
static void check_pair(uint64_t a,uint64_t b) { if(a!=expected[0] || b!=expected[1])bad=1; }
static int installed(void)
{
	uint64_t *slots=(uint64_t *)(uintptr_t)descriptor[3];
	return slots[1]==(uintptr_t)next_box && !memcmp(next_box,expected,sizeof expected);
}
uint64_t ilist_index(uint64_t *owner,uint64_t index)
{
	event(1);if(context!=2 || owner!=descriptor || index!=1)bad=1;return UINT64_MAX;
}
struct ilist_pair ilist_value(uint64_t a,uint64_t b)
{
	event(2);check_pair(a,b);if(context==2)descriptor[3]=(uintptr_t)items[1];return (struct ilist_pair){a,b};
}
struct ilist_pair ilist_own(uint64_t a,uint64_t b)
{
	event(3);check_pair(a,b);if(owned)bad=1;if(context==2)descriptor[3]=(uintptr_t)items[2];
	return (struct ilist_pair){UINT64_MAX,UINT64_MAX};
}
void *ilist_alloc(uint64_t bytes)
{
	event(4);uintptr_t alignment;__asm__ volatile("mov %0, sp" : "=r"(alignment));if(bytes!=16 || (alignment&15))bad=1;
	next_box[0]=next_box[1]=UINT64_MAX;
	__asm__ volatile("mov x1, #-1\nmov x9, #-1\nmov x10, #-1\nmov x11, #-1" ::: "x1","x9","x10","x11");
	return next_box;
}
struct ilist_pair ilist_release(uint64_t a,uint64_t b)
{
	event(5);if(a!=old_box[0] || b!=old_box[1] || (context==2&&!installed()))bad=1;
	return (struct ilist_pair){UINT64_MAX,UINT64_MAX};
}
uint64_t ilist_free(uint64_t *box)
{
	event(6);if(box!=old_box || (context==2&&!installed()))bad=1;box[0]=box[1]=UINT64_MAX;return UINT64_MAX;
}
void ilist_box_release(uint64_t *box)
{
	ilist_release(box[0], box[1]);
	ilist_free(box);
}
uint64_t ilist_root(uint64_t *owner) { event(7);if(owner!=descriptor || !installed())bad=1;return UINT64_MAX; }
extern uint64_t *ilist_pack(uint64_t,uint64_t),*ilist_word_false(uint64_t,uint64_t),*ilist_word_true(uint64_t,uint64_t);
extern void ilist_drop(uint64_t *);
#define DECL(o,m,b) extern void ilist_store_##o##_##m##_##b(uint64_t *,uint64_t,uint64_t,uint64_t)
#define ROW(o,m) DECL(o,m,false);DECL(o,m,true)
ROW(false,false);ROW(false,true);ROW(true,false);ROW(true,true);
static int check_events(const unsigned *wanted,unsigned count)
{
	if(event_count!=count || memcmp(events,wanted,count*sizeof *wanted))bad=1;return bad;
}
int check_interface_lists(void)
{
	const uint64_t values[]={0,1,UINT64_MAX,UINT64_C(0x8000000000000000)};
	void (*stores[2][2][2])(uint64_t *,uint64_t,uint64_t,uint64_t)={{{ilist_store_false_false_false,ilist_store_false_false_true},{ilist_store_false_true_false,ilist_store_false_true_true}},{{ilist_store_true_false_false,ilist_store_true_false_true},{ilist_store_true_true_false,ilist_store_true_true_true}}};
	uint64_t *(*words[2])(uint64_t,uint64_t)={ilist_word_false,ilist_word_true};
	for(unsigned a=0;a<4;a++)for(unsigned b=0;b<4;b++) {
		expected[0]=values[a];expected[1]=values[b];
		context=0;event_count=bad=0;
		uint64_t *result=ilist_pack(expected[0],expected[1]);const unsigned pack_events[]={4};
		if(result!=next_box || memcmp(next_box,expected,sizeof expected) || check_events(pack_events,1)) { fprintf(stderr,"interface list boxing %u/%u failed\n",a,b);return 1; }
		context=1;
		for(owned=0;owned<2;owned++) {
			event_count=bad=0;result=words[owned](expected[0],expected[1]);unsigned wanted[3]={2,4},count=2;if(!owned) { wanted[1]=3;wanted[2]=4;count=3; }
			if(result!=next_box || memcmp(next_box,expected,sizeof expected) || check_events(wanted,count)) { fprintf(stderr,"interface list value owned %u input %u/%u failed\n",owned,a,b);return 1; }
		}
		context=3;old_box=old_boxes[0];old_box[0]=expected[0];old_box[1]=expected[1];event_count=bad=0;ilist_drop(old_box);const unsigned release_events[]={5,6};
		if(check_events(release_events,2)) { fprintf(stderr,"interface list box cleanup %u/%u failed\n",a,b);return 1; }
		context=2;
		for(owned=0;owned<2;owned++)for(manual=0;manual<2;manual++)for(unsigned enabled=0;enabled<2;enabled++) {
			uint64_t owner[4]={0,3,3,(uintptr_t)items[0]};descriptor=owner;event_count=bad=0;
			for(unsigned row=0;row<3;row++) { old_boxes[row][0]=values[(a+row+1)%4];old_boxes[row][1]=values[(b+row+1)%4];items[row][0]=17;items[row][1]=(uintptr_t)old_boxes[row];items[row][2]=43; }
			old_box=old_boxes[owned?1:2];stores[owned][manual][enabled](owner,1,expected[0],expected[1]);
			unsigned wanted[7]={1,2},count=2;if(!owned)wanted[count++]=3;wanted[count++]=4;wanted[count++]=5;wanted[count++]=6;wanted[count++]=7;
			if(!installed())bad=1;for(unsigned row=0;row<3;row++)if(items[row][0]!=17 || items[row][2]!=43)bad=1;
			if(check_events(wanted,count)) { fprintf(stderr,"interface list store owned %u manual %u sanitizer %u input %u/%u failed\n",owned,manual,enabled,a,b);return 1; }
		}
	}
	return 0;
}

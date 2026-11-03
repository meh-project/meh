#include <stdint.h>
#include <stdio.h>

struct call_hold_pair { uint64_t first,second; };
static unsigned mode,bad,event_count,events[4];
static uint64_t first,second;
static const uint64_t sentinel=UINT64_C(0x6ab347e192f508cd);
static unsigned paired(void) { return mode==0||(mode>=2&&mode<=5)||mode==8||mode==9; }
static void event(unsigned kind) { if(event_count<4)events[event_count]=kind;else bad=1;event_count++; }
static struct call_hold_pair value(unsigned kind,uint64_t a,uint64_t b)
{
	event(kind);if(a!=first||b!=second||kind!=(mode==0?1:mode==8?3:2))bad=1;
	__asm__ volatile("mov x9, #-1\nmov x10, #-1" ::: "x9","x10");return (struct call_hold_pair){a,b};
}
struct call_hold_pair call_hold_borrowed(uint64_t a,uint64_t b) { return value(1,a,b); }
struct call_hold_pair call_hold_value(uint64_t a,uint64_t b) { return value(2,a,b); }
struct call_hold_pair call_hold_take(uint64_t a,uint64_t b) { return value(3,a,b); }
static void held(uint64_t a,const uint64_t *home,unsigned kind)
{
	event(kind);if(a!=first||home[0]!=first||home[1]!=(paired()?second:sentinel)||event_count!=2)bad=1;
}
struct call_hold_pair call_hold_interface(uint64_t a,uint64_t b,const uint64_t *home)
{
	held(a,home,4);if((mode!=3&&mode!=4)||b!=second)bad=1;return (struct call_hold_pair){UINT64_MAX,UINT64_MAX};
}
uint64_t call_hold_record(uint64_t a,uint64_t ignored,const uint64_t *home)
{
	(void)ignored;held(a,home,5);if(mode!=6)bad=1;return a+256;
}
uint64_t call_hold_collection(uint64_t a,uint64_t ignored,const uint64_t *home)
{
	(void)ignored;held(a,home,6);if(mode!=7)bad=1;return UINT64_MAX;
}
#define DECL(n,h) extern struct call_hold_pair call_hold_##n##_##h(uint64_t,uint64_t)
#define CASE(n) DECL(n,128);DECL(n,256)
CASE(0);CASE(1);CASE(2);CASE(3);CASE(4);CASE(5);CASE(6);CASE(7);CASE(8);CASE(9);
int check_call_argument_ownership(void)
{
#define ROW(n) {call_hold_##n##_128,call_hold_##n##_256}
	struct call_hold_pair (*probes[10][2])(uint64_t,uint64_t)={ROW(0),ROW(1),ROW(2),ROW(3),ROW(4),ROW(5),ROW(6),ROW(7),ROW(8),ROW(9)};
	const uint64_t values[]={0,1,UINT64_MAX,UINT64_C(0x8000000000000000)};
	for(mode=0;mode<10;mode++)for(unsigned home=0;home<2;home++)for(unsigned input=0;input<4;input++) {
		first=values[input];second=first^UINT64_C(0xb713a684e5c920df);bad=event_count=0;
		struct call_hold_pair result=probes[mode][home](first,second);
		unsigned ownership=mode==3||mode==4?4:mode==6?5:mode==7?6:0;
		if(result.first!=first+(mode==6?256:0)||result.second!=(paired()?second:sentinel)||event_count!=(ownership?2:1)||events[0]!=(mode==0?1:mode==8?3:2)||(ownership&&events[1]!=ownership))bad=1;
		if(bad) { fprintf(stderr,"call argument ownership mode %u home %u value %u failed\n",mode,home,input);return 1; }
	}
	return 0;
}

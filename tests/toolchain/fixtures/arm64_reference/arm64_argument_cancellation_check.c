#include <stdint.h>
#include <stdio.h>

static unsigned count,style,bad,registrations;
static uint64_t first,second,*home;
static const uint64_t sentinel=UINT64_C(0x53a8c419e26b70fd);
void arg_temp_slot_a(void) {}
void arg_temp_slot_b(void) {}
void arg_temp_slot_c(void) {}
void arg_temp_frame_release(void) {}
void arg_temp_home(uint64_t *pointer) { home=pointer; }
static unsigned base(void) { return (count*5+style)%2?384:256; }
static unsigned registered(void) { return count&&style!=1&&style!=4; }
void arg_temp_frame_register(int64_t offset,void (*release)(void))
{
	registrations++;
	if(!home||!registered()||offset!=(int64_t)base()-496||release!=arg_temp_frame_release||home[0]!=count) { bad=1;return; }
	void (*callbacks[])(void)={arg_temp_slot_a,arg_temp_slot_b,arg_temp_slot_c};
	for(unsigned index=0;index<count;index++) {
		if((int64_t)home[1+index*3]!=(int64_t)((5+index*3)*8)-(int64_t)base()||home[2+index*3]!=(uintptr_t)callbacks[index]||home[3+index*3]!=(1+count*3+index)*8||home[1+count*3+index]!=0)bad=1;
	}
	__asm__ volatile("mov x9, #-1\nmov x10, #-1" ::: "x9","x10");
}
void arg_temp_observe(uint64_t a,uint64_t b,uint64_t *pointer)
{
	if(pointer!=home||a!=first||b!=second||registrations!=registered())bad=1;
	if(home[-1]!=sentinel||home[13]!=sentinel)bad=1;
	for(unsigned index=0;index<3;index++)if(*(home+((int64_t)(5+index*3)*8-(int64_t)base())/8)!=first)bad=1;
	for(unsigned word=0;word<=12;word++) {
		uint64_t expected=sentinel;
		if(registered()&&word<=count*3)continue;
		if(word>=1+count*3&&word<1+count*4) {
			unsigned index=word-(1+count*3);
			if(registered())expected=0;
			if((style==1&&index+1==count)||(style==2&&index==0)||style==3)expected=1;
		}
		if(home[word]!=expected)bad=1;
	}
}
#define DECL(n,s) extern void arg_temp_##n##_##s(uint64_t,uint64_t)
#define CASE(n) DECL(n,0);DECL(n,1);DECL(n,2);DECL(n,3);DECL(n,4)
CASE(0);CASE(1);CASE(2);CASE(3);
int check_argument_cancellation(void)
{
#define ROW(n) {arg_temp_##n##_0,arg_temp_##n##_1,arg_temp_##n##_2,arg_temp_##n##_3,arg_temp_##n##_4}
	void (*probes[4][5])(uint64_t,uint64_t)={ROW(0),ROW(1),ROW(2),ROW(3)};
	const uint64_t inputs[]={0,1,UINT64_MAX,UINT64_C(0x8000000000000000)};
	for(count=0;count<4;count++)for(style=0;style<5;style++)for(unsigned input=0;input<4;input++) {
		first=inputs[input];second=first^UINT64_C(0xd614e39725a8cb40);bad=registrations=0;home=0;
		probes[count][style](first,second);
		if(bad) { fprintf(stderr,"argument cancellation count %u style %u input %u failed\n",count,style,input);return 1; }
	}
	return 0;
}

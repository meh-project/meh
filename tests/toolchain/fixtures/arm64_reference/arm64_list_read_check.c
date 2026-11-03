#include <stdint.h>
#include <stdio.h>
#include <string.h>

static uint64_t *home,*descriptor,*box,*items,copy[3],expected[3];
static unsigned mode,owned,count,events[3],bad;
void read_home(uint64_t *frame) { home=frame; }
static void event(unsigned kind) { if(count<3)events[count]=kind;else bad=1;count++;__asm__ volatile("fmov d0, xzr" ::: "v0"); }
struct read_pair { uint64_t first,second; };
#define RETAIN(n) struct read_pair read_retain_##n(uint64_t value) { event(n);if(value!=expected[0])bad=1;return (struct read_pair){UINT64_MAX,UINT64_MAX}; }
RETAIN(1) RETAIN(2) RETAIN(3) RETAIN(4) RETAIN(5)
uint64_t *read_copy(const uint64_t *value) { event(6);memcpy(copy,value,sizeof copy);return copy; }
struct read_pair read_drop(uint64_t *value)
{
	event(7);
	if(value!=descriptor)bad=1;
	if(mode==18) { if(home[21]!=(uintptr_t)&home[24]||memcmp(&home[24],expected,sizeof expected))bad=1; }
	else {
		if(home[21]!=expected[0])bad=1;
		if(mode>=15&&home[22]!=expected[1])bad=1;
	}
	if(mode==5)memset(items,0xff,3);else for(unsigned word=0;word<3;word++)items[word]=UINT64_MAX;
	if(mode>=14)for(unsigned word=0;word<3;word++)box[word]=UINT64_MAX;
	return (struct read_pair){UINT64_MAX,UINT64_MAX};
}
#define DECL(n,o,b) extern void list_read_##n##_##o##_##b(void *,uint64_t,uint64_t *,uint64_t *)
#define ROW(n) DECL(n,false,false);DECL(n,false,true);DECL(n,true,false);DECL(n,true,true)
ROW(0);ROW(1);ROW(2);ROW(3);ROW(4);ROW(5);ROW(6);ROW(7);ROW(8);ROW(9);ROW(10);ROW(11);ROW(12);ROW(13);ROW(14);ROW(15);ROW(16);ROW(17);ROW(18);
#define FUNCTIONS(n) {{list_read_##n##_false_false,list_read_##n##_false_true},{list_read_##n##_true_false,list_read_##n##_true_true}}
static uint64_t normalise(uint64_t value)
{
	if(mode==1)return value!=0;
	const unsigned widths[]={64,64,8,16,32,8,16,32,64};
	if(mode>=9||widths[mode]==64)return value;
	unsigned width=widths[mode];uint64_t mask=(UINT64_C(1)<<width)-1,result=value&mask;
	if(mode>=2&&mode<=4&&(result&(UINT64_C(1)<<(width-1))))result|=~mask;
	return result;
}
int check_list_reads(void)
{
	void (*probes[19][2][2])(void *,uint64_t,uint64_t *,uint64_t *)={FUNCTIONS(0),FUNCTIONS(1),FUNCTIONS(2),FUNCTIONS(3),FUNCTIONS(4),FUNCTIONS(5),FUNCTIONS(6),FUNCTIONS(7),FUNCTIONS(8),FUNCTIONS(9),FUNCTIONS(10),FUNCTIONS(11),FUNCTIONS(12),FUNCTIONS(13),FUNCTIONS(14),FUNCTIONS(15),FUNCTIONS(16),FUNCTIONS(17),FUNCTIONS(18)};
	const uint64_t values[]={0,1,UINT64_MAX,UINT64_C(0x8000000000000000)};
	for(mode=0;mode<19;mode++)for(owned=0;owned<2;owned++)for(unsigned enabled=0;enabled<2;enabled++)for(unsigned input=0;input<4;input++) {
		uint64_t data[3]={values[input],values[input]^UINT64_C(0x6ab347e192f508cd),17};
		uint64_t storage[3]={0,values[input],0},owner[4]={0,3,3,0},result[3]={0};
		_Alignas(8) unsigned char bytes[3]={0,(unsigned char)values[input],0};
		uint64_t original[3];memcpy(original,data,sizeof original);
		box=data;items=mode==5?(uint64_t *)bytes:storage;descriptor=owner;owner[3]=(uintptr_t)items;
		if(mode>=14)storage[1]=(uintptr_t)data;
		if(mode==14) { expected[0]=(uintptr_t)copy;expected[1]=expected[2]=0; }
		else if(mode>=15)memcpy(expected,data,sizeof expected);
		else { expected[0]=normalise(values[input]);expected[1]=expected[2]=0; }
		count=bad=0;probes[mode][owned][enabled](items,1,descriptor,result);
		unsigned wanted[2],wanted_count=0;
		if(mode==14)wanted[wanted_count++]=6;
		if(owned) { if(mode==11)wanted[wanted_count++]=1;else if(mode==12)wanted[wanted_count++]=2;else if(mode==13)wanted[wanted_count++]=3;else if(mode==15)wanted[wanted_count++]=4;else if(mode==17)wanted[wanted_count++]=5;wanted[wanted_count++]=7; }
		unsigned words=mode==18?3:mode>=15?2:1;
		if(count!=wanted_count||memcmp(events,wanted,wanted_count*sizeof *wanted)||memcmp(result,expected,words*sizeof *result)||(mode==14&&memcmp(copy,original,sizeof copy)))bad=1;
		if(bad) { fprintf(stderr,"list read mode %u owned %u sanitizer %u input %u failed\n",mode,owned,enabled,input);return 1; }
	}
	return 0;
}

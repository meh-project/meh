#include <stdint.h>
#include <stdio.h>
#include <string.h>

static uint64_t root[4],words[3],expected[3],seed;
static unsigned char bytes[3];
static unsigned mode,count,pooled,value_count,event_count,events[16],bad;
static void event(unsigned kind) { if(event_count<16)events[event_count]=kind;else bad=1;event_count++; }
static unsigned owner_kind(void) { return mode==11?1:mode==12?3:mode==13?2:mode==14?4:0; }
static uint64_t normalise(uint64_t value)
{
	if(mode==1)return value!=0;
	const unsigned widths[]={64,64,8,16,32,8,16,32,64};if(mode>=9||widths[mode]==64)return value;
	unsigned width=widths[mode];uint64_t mask=(UINT64_C(1)<<width)-1,result=value&mask;
	if(mode>=2&&mode<=4&&(result&(UINT64_C(1)<<(width-1))))result|=~mask;return result;
}
static uint64_t pattern(unsigned index) { return seed^(UINT64_C(0x6ab347e192f508cd)*index); }
static void prefix(unsigned length)
{
	if(length>3) { bad=1;return; }
	for(unsigned index=0;index<length;index++)if((mode==5?bytes[index]:words[index])!=expected[index])bad=1;
}
void *ctor_alloc(uint64_t size)
{
	event(1);if(mode==5||size!=count*8)bad=1;return size?words:NULL;
}
void *ctor_list(uint64_t length,uint64_t *data)
{
	event(2);if(mode==5||length!=count||data!=(count?words:NULL))bad=1;root[1]=root[2]=length;root[3]=(uintptr_t)data;return root;
}
void *ctor_bytes(uint64_t length)
{
	event(3);if(mode!=5||length)bad=1;root[1]=0;root[2]=3;root[3]=(uintptr_t)bytes;return root;
}
static uint64_t value(unsigned iface,uint64_t input,uint64_t index)
{
	event((iface?30:10)+(unsigned)index);if(iface!=(mode==15)||input!=seed||index!=value_count||index>=count)bad=1;
	prefix(value_count);value_count++;return pattern((unsigned)index);
}
uint64_t ctor_value(uint64_t input,uint64_t index) { return value(0,input,index); }
uint64_t ctor_iface(uint64_t input,uint64_t index) { return value(1,input,index); }
static uint64_t own(unsigned kind,uint64_t object)
{
	unsigned index=value_count-1;event(50+index);if(!value_count||index>=count||kind!=owner_kind()||object!=normalise(pattern(index)))bad=1;
	__asm__ volatile("mov x9, #-1\nmov x10, #-1" ::: "x9","x10");return kind==4?object+256:object;
}
#define OWN(n) uint64_t ctor_own##n(uint64_t object) { return own(n,object); }
OWN(1) OWN(2) OWN(3) OWN(4)
uint64_t ctor_append(uint64_t *owner,uint64_t object)
{
	unsigned index=(unsigned)root[1];event(70+index);if(mode!=5||owner!=root||index>=count||object!=expected[index])bad=1;
	if(index<3)bytes[index]=(unsigned char)object;root[1]++;return UINT64_MAX;
}
struct ctor_pair { uint64_t first,second; };
struct ctor_pair ctor_pool(uint64_t *owner)
{
	event(90);prefix(count);if(!pooled||owner!=root||root[1]!=count)bad=1;return (struct ctor_pair){UINT64_MAX,UINT64_MAX};
}
#define DECL(n,c,p) extern uint64_t *ctor_##n##_##c##_##p(uint64_t)
#define COUNT(n,c) DECL(n,c,false);DECL(n,c,true)
#define ROW(n) COUNT(n,0);COUNT(n,1);COUNT(n,3)
ROW(0);ROW(1);ROW(2);ROW(3);ROW(4);ROW(5);ROW(6);ROW(7);ROW(8);ROW(9);ROW(10);ROW(11);ROW(12);ROW(13);ROW(14);ROW(15);ROW(16);ROW(17);ROW(18);
extern uint64_t *ctor_empty_0(void),*ctor_empty_5(void);
static void reset(uint64_t input)
{
	seed=input;bad=value_count=event_count=0;memset(root,0,sizeof root);memset(words,0xa5,sizeof words);memset(bytes,0xa5,sizeof bytes);
	for(unsigned index=0;index<3;index++)expected[index]=normalise(pattern(index))+(mode==14?256:0);
}
int check_list_literals(void)
{
#define PAIR(n,c) {ctor_##n##_##c##_false,ctor_##n##_##c##_true}
#define FUNCTIONS(n) {PAIR(n,0),PAIR(n,1),PAIR(n,3)}
	uint64_t *(*probes[19][3][2])(uint64_t)={FUNCTIONS(0),FUNCTIONS(1),FUNCTIONS(2),FUNCTIONS(3),FUNCTIONS(4),FUNCTIONS(5),FUNCTIONS(6),FUNCTIONS(7),FUNCTIONS(8),FUNCTIONS(9),FUNCTIONS(10),FUNCTIONS(11),FUNCTIONS(12),FUNCTIONS(13),FUNCTIONS(14),FUNCTIONS(15),FUNCTIONS(16),FUNCTIONS(17),FUNCTIONS(18)};
	const uint64_t values[]={0,1,UINT64_MAX,UINT64_C(0x8000000000000000)};const unsigned counts[]={0,1,3};
	for(mode=0;mode<19;mode++)for(unsigned length=0;length<3;length++)for(pooled=0;pooled<2;pooled++)for(unsigned input=0;input<4;input++) {
		count=counts[length];reset(values[input]);uint64_t *result=probes[mode][length][pooled](seed);prefix(count);
		unsigned wanted[16],total=0;if(mode==5)wanted[total++]=3;else { wanted[total++]=1;wanted[total++]=2; }
		for(unsigned index=0;index<count;index++) { wanted[total++]=(mode==15?30:10)+index;if(mode==5)wanted[total++]=70+index;else if(owner_kind())wanted[total++]=50+index; }if(pooled)wanted[total++]=90;
		if(result!=root||root[1]!=count||value_count!=count||event_count!=total||memcmp(events,wanted,total*sizeof *wanted))bad=1;
		if(bad) { fprintf(stderr,"list literal type %u count %u pool %u input %u failed\n",mode,count,pooled,input);return 1; }
	}
	for(unsigned bytes_mode=0;bytes_mode<2;bytes_mode++) {
		mode=bytes_mode?5:0;count=pooled=0;reset(0);uint64_t *result=bytes_mode?ctor_empty_5():ctor_empty_0();
		if(result!=root||root[1]||value_count||event_count!=1||events[0]!=(bytes_mode?3:2)||bad) { fprintf(stderr,"empty list kind %u failed\n",mode);return 1; }
	}
	return 0;
}

#include <stdint.h>
#include <stdio.h>
#include <string.h>

static uint64_t box[17], first, second;
static unsigned wanted_words, wanted_own, allocations, retains, bad;
struct word_pair { uint64_t first, second; };
struct word_pair list_word_own(uint64_t a, uint64_t b)
{
	if(a != first || b != second || allocations || retains++)bad=1;
	return (struct word_pair){UINT64_MAX, UINT64_MAX};
}
void *list_word_alloc(uint64_t bytes)
{
	if(bytes != wanted_words*8 || retains != wanted_own || allocations++)bad=1;
	uintptr_t alignment;__asm__ volatile("mov %0, sp" : "=r"(alignment));if(alignment&15)bad=1;
	memset(box,0xa5,sizeof box);
	__asm__ volatile("mov x9, #-1\nmov x10, #-1\nmov x11, #-1" ::: "x9","x10","x11");
	return box;
}
#define DECL(n) extern uint64_t list_word_##n(uint64_t,uint64_t)
DECL(0);DECL(1);DECL(2);DECL(3);DECL(4);DECL(5);DECL(6);DECL(7);DECL(8);DECL(9);DECL(10);DECL(11);DECL(12);DECL(13);DECL(14);DECL(15);DECL(16);
static uint64_t bits(double value) { uint64_t result;memcpy(&result,&value,8);return result; }
static uint64_t normalise(unsigned mode,uint64_t value)
{
	if(mode==1)return value!=0;
	const unsigned widths[]={64,64,8,16,32,8,16,32,64};
	if(mode>=9 || widths[mode]==64)return value;
	unsigned width=widths[mode];uint64_t mask=(UINT64_C(1)<<width)-1,result=value&mask;
	if(mode>=2&&mode<=4&&(result&(UINT64_C(1)<<(width-1))))result|=~mask;
	return result;
}
int check_list_words(void)
{
	uint64_t (*probes[])(uint64_t,uint64_t)={list_word_0,list_word_1,list_word_2,list_word_3,list_word_4,list_word_5,list_word_6,list_word_7,list_word_8,list_word_9,list_word_10,list_word_11,list_word_12,list_word_13,list_word_14,list_word_15,list_word_16};
	const uint64_t inputs[]={0,1,127,128,255,UINT64_C(0x7ff8000000000042),UINT64_C(0x8000000000000000),UINT64_MAX};
	for(unsigned mode=0;mode<17;mode++)for(unsigned input=0;input<sizeof inputs/sizeof *inputs;input++) {
		uint64_t data[17];for(unsigned word=0;word<17;word++)data[word]=inputs[input]^(UINT64_C(0xfedcba9876543210)*word);
		first=data[0];second=data[1];wanted_own=mode==14;wanted_words=mode<13?0:mode<15?2:mode==15?3:17;allocations=retains=bad=0;
		uint64_t result=probes[mode](mode>=15?(uintptr_t)data:first,second);
		if(mode<13) {
			uint64_t expected=normalise(mode,first);
			if(mode==11)expected=bits((double)(int8_t)first);if(mode==12)expected=bits((double)first);
			if(result!=expected || allocations || retains)bad=1;
		} else if(result!=(uintptr_t)box || allocations!=1 || retains!=wanted_own || memcmp(box,data,wanted_words*8))bad=1;
		if(bad) { fprintf(stderr,"list word mode %u input %u failed\n",mode,input);return 1; }
	}
	return 0;
}

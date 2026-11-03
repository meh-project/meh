#include <stdint.h>
#include <stdio.h>
#include <string.h>

static uint64_t root[4],original[8],grown[8],value,initial_length,initial_capacity;
static unsigned byte_mode,grow_calls,append_calls,bad;

void append_grow(uint64_t *owner,uint64_t length)
{
	grow_calls++;
	if(byte_mode||owner!=root||length!=initial_length||root[1]!=length||root[2]!=length||grow_calls!=1)bad=1;
	memcpy(grown,original,sizeof grown);memset(original,0xa5,sizeof original);
	root[2]=8;root[3]=(uintptr_t)grown;
	__asm__ volatile("mov x9, #-1\nmov x10, #-1\nmov x11, #-1\nmov x12, #-1" ::: "x9","x10","x11","x12");
}
uint64_t append_bytes(uint64_t *owner,uint64_t item)
{
	append_calls++;
	if(!byte_mode||owner!=root||item!=value||append_calls!=1||root[1]!=initial_length)bad=1;
	if(root[1]==root[2]) { root[2]=8;root[3]=(uintptr_t)grown;memcpy(grown,original,sizeof grown); }
	((unsigned char *)(uintptr_t)root[3])[root[1]++]=(unsigned char)item;
	return UINT64_MAX;
}
extern uint64_t *append_storage_false_false(uint64_t *,uint64_t),*append_storage_false_true(uint64_t *,uint64_t);
extern uint64_t *append_storage_true_false(uint64_t *,uint64_t),*append_storage_true_true(uint64_t *,uint64_t);
extern uint64_t append_indexed_0(uint64_t *,uint64_t,uint64_t),append_indexed_1(uint64_t *,uint64_t,uint64_t),append_indexed_2(uint64_t *,uint64_t,uint64_t);
int check_list_append_storage(void)
{
	uint64_t *(*probes[2][2])(uint64_t *,uint64_t)={{append_storage_false_false,append_storage_false_true},{append_storage_true_false,append_storage_true_true}};
	const uint64_t values[]={0,1,UINT64_MAX,UINT64_C(0x8000000000000080)};
	const unsigned lengths[]={0,1,3,0,1,3},capacities[]={0,1,3,2,3,5};
	for(byte_mode=0;byte_mode<2;byte_mode++)for(unsigned enabled=0;enabled<2;enabled++)for(unsigned shape=0;shape<6;shape++)for(unsigned input=0;input<4;input++) {
		initial_length=lengths[shape];initial_capacity=capacities[shape];value=values[input];bad=grow_calls=append_calls=0;
		for(unsigned i=0;i<8;i++)original[i]=UINT64_C(0x1234567890abcdef)^i;
		unsigned char before[sizeof original];memcpy(before,original,sizeof before);memset(grown,0xcc,sizeof grown);
		root[0]=UINT64_C(0xabcdef);root[1]=initial_length;root[2]=initial_capacity;root[3]=(uintptr_t)original;
		uint64_t *result=probes[byte_mode][enabled](root,value),*data=(void *)(uintptr_t)root[3];unsigned grows=initial_length==initial_capacity;
		if(result!=root||root[0]!=UINT64_C(0xabcdef)||root[1]!=initial_length+1||root[2]!=(grows?8:initial_capacity)||data!=(grows?grown:original)||grow_calls!=(!byte_mode&&grows)||append_calls!=byte_mode)bad=1;
		if(byte_mode) {
			if(((unsigned char *)data)[initial_length]!=(unsigned char)value||memcmp(data,before,initial_length)||memcmp((unsigned char *)data+initial_length+1,before+initial_length+1,sizeof before-initial_length-1))bad=1;
		} else {
			for(unsigned i=0;i<8;i++)if(data[i]!=(i==initial_length?value:(UINT64_C(0x1234567890abcdef)^i)))bad=1;
		}
		if(bad) { fprintf(stderr,"append storage byte %u sanitizer %u shape %u value %u failed\n",byte_mode,enabled,shape,input);return 1; }
	}
	uint64_t (*indexed[])(uint64_t *,uint64_t,uint64_t)={append_indexed_0,append_indexed_1,append_indexed_2};
	for(unsigned operation=0;operation<3;operation++)for(unsigned index=0;index<3;index++)for(unsigned input=0;input<4;input++) {
		uint64_t data[]={3,5,7},expected[]={3,5,7};if(operation==1)expected[index]=values[input];
		uint64_t result=indexed[operation](data,index,values[input]);
		if(result!=(operation==1?values[input]:expected[index])||memcmp(data,expected,sizeof data)) { fprintf(stderr,"append indexed operation %u index %u value %u failed\n",operation,index,input);return 1; }
	}
	return 0;
}

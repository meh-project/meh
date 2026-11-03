#include <stdint.h>
#include <stdio.h>
#include <string.h>
#define DECL(n) extern void record_arg_##n(const void *,void *)
DECL(1);DECL(2);DECL(3);DECL(4);DECL(5);
static uint64_t allocation[10],requested,calls;
void *record_arg_alloc(uint64_t size)
{
	requested=size;calls++;
	for(unsigned i=0;i<10;i++)allocation[i]=UINT64_C(0xdead7241ac69beef);
	return allocation+1;
}
int check_record_arguments(void)
{
	void (*probes[])(const void *,void *)={record_arg_1,record_arg_2,record_arg_3,record_arg_4,record_arg_5};
	const unsigned counts[]={1,2,4,3,5};
	const uint64_t patterns[]={0,UINT64_MAX,UINT64_C(0x8000000080008080),UINT64_C(0x39e1ac84d7526bf0)},guard=UINT64_C(0xdead7241ac69beef);
	for(unsigned shape=0;shape<5;shape++)for(unsigned missing=0;missing<2;missing++)for(unsigned pattern=0;pattern<4;pattern++) {
		uint64_t source[5],original[5],output[7],expected[7];
		for(unsigned i=0;i<5;i++)original[i]=source[i]=patterns[pattern]^(UINT64_C(0xa315d479eb6208cf)*i);
		for(unsigned i=0;i<7;i++)expected[i]=output[i]=guard;
		for(unsigned i=0;i<counts[shape];i++)expected[i+1]=missing?0:source[i];
		if(!missing) {
			if(shape==0||shape==3||shape==4)expected[1]=source[0]&255;
			if(shape==1) { expected[1]=(uint64_t)(int64_t)(int8_t)source[0];expected[2]=source[1]&65535; }
			if(shape==3) {expected[2]=source[1]&255;expected[3]=source[2]&255;}
			if(shape==4)expected[5]=(uint64_t)(int64_t)(int16_t)source[4];
		}
		requested=calls=0;
		probes[shape](missing?NULL:source,output+1);
		if(memcmp(output,expected,sizeof output)||memcmp(source,original,sizeof source)) {fprintf(stderr,"record argument shape %u missing %u pattern %u failed\n",shape+1,missing,pattern);return 1;}
		if(shape>=3&&(calls!=1||requested!=counts[shape]*8||allocation[0]!=guard||allocation[1+counts[shape]]!=guard)) {fputs("record argument allocation size or guard failed\n",stderr);return 1;}
		if(shape<3&&calls) {fputs("small record allocated canonical memory\n",stderr);return 1;}
	}
	return 0;
}

#include <stdint.h>
#include <stdio.h>
#include <string.h>
#define DECL(n,p) extern void record_result_##n##_##p(const void *,void *)
#define CASE(n) DECL(n,false);DECL(n,true)
CASE(1);CASE(2);CASE(3);CASE(4);CASE(5);
static uint64_t private_words[7],zeros,frees;
static const void *freed;
uint64_t *result_zero(void)
{
	zeros++;
	for(unsigned i=0;i<7;i++)private_words[i]=UINT64_C(0xdead7241ac69beef);
	__asm__ volatile("mov x1, #81\nmov x2, #82\nmov x3, #83\nmov x4, #84\nmov x5, #85\nmov x6, #86\nmov x7, #87\nfmov d0, x1\nfmov d1, x2\nfmov d2, x3\nfmov d3, x4\nfmov d4, x5\nfmov d5, x6\nfmov d6, x7\nfmov d7, x1" ::: "x1","x2","x3","x4","x5","x6","x7","v0","v1","v2","v3","v4","v5","v6","v7","memory");
	return private_words+1;
}
void result_free(void *pointer)
{
	frees++;freed=pointer;
	__asm__ volatile("mov x0, #99" ::: "x0","memory");
}
int check_record_results(void)
{
#define ROW(n) {record_result_##n##_false,record_result_##n##_true}
	void (*probes[5][2])(const void *,void *)={ROW(1),ROW(2),ROW(3),ROW(4),ROW(5)};
	const unsigned counts[]={1,2,4,3,5};
	const uint64_t patterns[]={0,UINT64_MAX,UINT64_C(0x8000000080008080),UINT64_C(0x39e1ac84d7526bf0)},guard=UINT64_C(0xdead7241ac69beef);
	for(unsigned shape=0;shape<5;shape++)for(unsigned tuple=0;tuple<2;tuple++)for(unsigned pattern=0;pattern<4;pattern++) {
		uint64_t source[5],original[5],output[4]={guard,guard,guard,guard},expected[7];
		for(unsigned i=0;i<5;i++)original[i]=source[i]=patterns[pattern]^(UINT64_C(0xa315d479eb6208cf)*i);
		for(unsigned i=0;i<7;i++)expected[i]=guard;
		for(unsigned i=0;i<counts[shape];i++)expected[i+1]=source[i];
		if(shape==0||shape==3||shape==4) {expected[1]=guard;memcpy(expected+1,source,1);}
		if(shape==1) {expected[1]=expected[2]=guard;memcpy(expected+1,source,1);memcpy(expected+2,source+1,2);}
		if(shape==3) {expected[2]=expected[3]=guard;memcpy(expected+2,source+1,1);memcpy(expected+3,source+2,1);}
		if(shape==4) {expected[5]=guard;memcpy(expected+5,source+4,2);}
		zeros=frees=0;freed=NULL;
		probes[shape][tuple](source,output+1);
		if(output[0]!=guard||output[3]!=guard||output[1]!=(uintptr_t)(private_words+1)||output[2]!=(tuple?(uintptr_t)(private_words+1):guard)||memcmp(private_words,expected,sizeof expected)||memcmp(source,original,sizeof source)||zeros!=1||frees!=(!tuple&&shape>=3)||(frees&&freed!=source)) {
			fprintf(stderr,"record result shape %u tuple %u pattern %u failed\n",shape+1,tuple,pattern);return 1;
		}
	}
	return 0;
}

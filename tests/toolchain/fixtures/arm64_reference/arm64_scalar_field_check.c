#include <stdint.h>
#include <stdio.h>
#include <string.h>

#define DECL(n,b) extern void scalar_field_##n##_##b##_8(uint64_t *,uint64_t)
#define ROW(n) DECL(n,false);DECL(n,true)
ROW(0);ROW(1);ROW(2);ROW(3);ROW(4);ROW(5);ROW(6);ROW(7);ROW(8);ROW(9);ROW(10);
#define ZERO(n) extern void construct_zero_field_##n(void *)
ZERO(0);ZERO(1);ZERO(2);ZERO(3);ZERO(4);ZERO(5);ZERO(6);ZERO(7);ZERO(8);ZERO(9);ZERO(10);
#define PAIR(n) {scalar_field_##n##_false_8,scalar_field_##n##_true_8}
int check_scalar_fields(void)
{
	void (*probes[11][2])(uint64_t *,uint64_t)={PAIR(0),PAIR(1),PAIR(2),PAIR(3),PAIR(4),PAIR(5),PAIR(6),PAIR(7),PAIR(8),PAIR(9),PAIR(10)};
	const unsigned widths[]={8,1,1,2,4,1,2,4,8,8,8};
	const uint64_t values[]={0,1,UINT64_MAX,UINT64_C(0x8000000000000000),128,32768,UINT64_C(0x80000000),UINT64_C(0x6ab347e192f508cd)};
	for(unsigned kind=0;kind<11;kind++)for(unsigned enabled=0;enabled<2;enabled++)for(unsigned input=0;input<8;input++) {
		uint64_t object[]={UINT64_C(0x123456789abcdef0),UINT64_C(0xfedcba9876543210),UINT64_C(0x8765432112345678)},expected[3];
		memcpy(expected,object,sizeof expected);
		uint64_t value=kind==1?(values[input]!=0):values[input];
		memcpy((char *)expected+8,&value,widths[kind]);
		probes[kind][enabled](object,values[input]);
		if(memcmp(object,expected,sizeof object)) { fprintf(stderr,"scalar field kind %u sanitizer %u input %u failed\n",kind,enabled,input);return 1; }
	}
	void (*zero[11])(void *) = {construct_zero_field_0,construct_zero_field_1,construct_zero_field_2,construct_zero_field_3,construct_zero_field_4,construct_zero_field_5,construct_zero_field_6,construct_zero_field_7,construct_zero_field_8,construct_zero_field_9,construct_zero_field_10};
	for (unsigned kind=0;kind<11;kind++) {
		unsigned width=widths[kind],offset=width==1?17:width==2?18:width==4?20:24;
		unsigned char memory[40],expected[40];
		memset(memory,0xa5,sizeof memory);memcpy(expected,memory,sizeof memory);
		memset(expected+offset,0,width);zero[kind](memory);
		if(memcmp(memory,expected,sizeof memory)) { fprintf(stderr,"constructor field kind %u width %u overwrote adjacent bytes\n",kind,width);return 1; }
	}
	return 0;
}

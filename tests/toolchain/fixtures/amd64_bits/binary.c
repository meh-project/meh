#include <stdint.h>
#include <stdio.h>
#ifndef BITS_PREFIX
#define BITS_PREFIX "bits."
#endif
#define BINARY_DECL(name,width) extern uint64_t name##width(uint64_t,uint64_t) __asm__(BITS_PREFIX #name #width)
#define BINARY_WIDTH(width) \
	BINARY_DECL(Add,width);BINARY_DECL(Sub,width);BINARY_DECL(Mul,width);BINARY_DECL(Div,width);BINARY_DECL(Rem,width); \
	BINARY_DECL(Shl,width);BINARY_DECL(Shr,width);BINARY_DECL(Min,width);BINARY_DECL(Max,width); \
	BINARY_DECL(SatAdd,width);BINARY_DECL(SatSub,width);BINARY_DECL(SatMul,width)
BINARY_WIDTH(8);BINARY_WIDTH(16);BINARY_WIDTH(32);BINARY_WIDTH(64);
#define BINARY_ROW(width) {Add##width,Sub##width,Mul##width,Div##width,Rem##width,Shl##width,Shr##width,Min##width,Max##width,SatAdd##width,SatSub##width,SatMul##width}
extern uint64_t BinaryOrdered(uint64_t,uint64_t) __asm__(BITS_PREFIX "BinaryOrdered");
extern uint64_t BinaryZeroOrdered(uint64_t,uint64_t) __asm__(BITS_PREFIX "BinaryZeroOrdered");
extern double BinaryLive(uint64_t,uint64_t,uint64_t,double) __asm__(BITS_PREFIX "BinaryLive");
static uint64_t binary_mask(unsigned width) { return width==64 ? UINT64_MAX : (UINT64_C(1)<<width)-1; }
static uint64_t binary_expected(unsigned op,unsigned width,uint64_t a,uint64_t b)
{
	uint64_t mask=binary_mask(width);a&=mask;b&=mask;
	__uint128_t wide;
	switch(op) {
	case 0:return (a+b)&mask;
	case 1:return (a-b)&mask;
	case 2:return (uint64_t)((__uint128_t)a*b)&mask;
	case 3:return b ? a/b : 0;
	case 4:return b ? a%b : 0;
	case 5:return (a<<(b&(width-1)))&mask;
	case 6:return a>>(b&(width-1));
	case 7:return a<b ? a : b;
	case 8:return a>b ? a : b;
	case 9:wide=(__uint128_t)a+b;return wide>mask ? mask : (uint64_t)wide;
	case 10:return a<b ? 0 : a-b;
	default:wide=(__uint128_t)a*b;return wide>mask ? mask : (uint64_t)wide;
	}
}
static int check_binary(uint64_t a,uint64_t b)
{
	static uint64_t (*const functions[4][12])(uint64_t,uint64_t)={BINARY_ROW(8),BINARY_ROW(16),BINARY_ROW(32),BINARY_ROW(64)};
	unsigned widths[]={8,16,32,64};
	for (unsigned w=0;w<4;w++) for (unsigned op=0;op<12;op++) {
		uint64_t expected=binary_expected(op,widths[w],a,b),actual=functions[w][op](a,b);
		if (expected!=actual) { fprintf(stderr,"raw binary failure: op=%u width=%u a=%016llx b=%016llx expected=%016llx actual=%016llx\n",op,widths[w],(unsigned long long)a,(unsigned long long)b,(unsigned long long)expected,(unsigned long long)actual);return 1; }
	}
	uint64_t difference=binary_expected(1,8,a,b),quotient=binary_expected(3,8,a,b);
	double expected=2.5+(double)UINT64_C(0x123456789abcdef)+(double)binary_expected(11,64,a,b)+(double)binary_expected(7,32,a,b);
	if (BinaryOrdered(a,b)!=difference || BinaryZeroOrdered(a,b)!=quotient || BinaryLive(a,b,UINT64_C(0x123456789abcdef),2.5)!=expected) {
		fprintf(stderr,"raw binary operand order or live integer/FP value failed\n");return 1;
	}
	return 0;
}
static int check_binary_lanes(void)
{
	uint64_t values[]={0,1,2,3,7,8,15,16,31,32,63,64,127,128,255,256,257,32767,32768,65535,65536,UINT64_C(0x7fffffff),UINT64_C(0x80000000),UINT64_C(0xffffffff),UINT64_C(0x100000000),UINT64_C(0x7fffffffffffffff),UINT64_C(0x8000000000000000),UINT64_MAX-1,UINT64_MAX};
	for (unsigned i=0;i<sizeof values/sizeof values[0];i++) for (unsigned j=0;j<sizeof values/sizeof values[0];j++) if(check_binary(values[i],values[j])) return 1;
	uint64_t state=UINT64_C(0x123456789abcdef);
	for (unsigned i=0;i<1024;i++) { state^=state<<13;state^=state>>7;state^=state<<17;if(check_binary(state,state>>27)) return 1; }
	puts("48 binary lanes: independent wide-integer oracle, saturation, zero division, shifts and operand order pass");
	return 0;
}

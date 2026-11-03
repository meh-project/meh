#include <stdint.h>
#include <stdio.h>
#define DECL(n) extern uint64_t zero_call_##n(void)
DECL(0);DECL(1);DECL(2);DECL(3);DECL(4);DECL(5);
static unsigned calls[4];
uint64_t zero_Root(void) {calls[0]++;return UINT64_C(0x8000000000000001);}
uint64_t zero_Left(void) {calls[1]++;return UINT64_C(0x39e1ac84d7526bf0);}
uint64_t zero_Right(void) {calls[2]++;return UINT64_MAX;}
uint64_t zero_Shared(void) {calls[3]++;return 0;}
int check_struct_zeros(void)
{
	uint64_t (*probes[])(void)={zero_call_0,zero_call_1,zero_call_2,zero_call_3,zero_call_4,zero_call_5};
	const unsigned targets[]={0,1,2,3,0,0};
	const uint64_t values[]={UINT64_C(0x8000000000000001),UINT64_C(0x39e1ac84d7526bf0),UINT64_MAX,0};
	for(unsigned index=0;index<6;index++) {
		for(unsigned target=0;target<4;target++)calls[target]=0;
		if(probes[index]()!=values[targets[index]]) {fprintf(stderr,"zero call %u returned incorrect bits\n",index);return 1;}
		for(unsigned target=0;target<4;target++)if(calls[target]!=(target==targets[index])) {fprintf(stderr,"zero call %u reached incorrect helper\n",index);return 1;}
	}
	return 0;
}

#define CHECKED_DECL(op,w) extern uint64_t Check##op##w(uint64_t,uint64_t,uint64_t) __asm__(BITS_PREFIX "Check" #op #w)
#define CHECKED_WIDTH(w) CHECKED_DECL(Add,w);CHECKED_DECL(Sub,w);CHECKED_DECL(Mul,w);CHECKED_DECL(Div,w);CHECKED_DECL(Rem,w);CHECKED_DECL(Shl,w);CHECKED_DECL(Shr,w)
CHECKED_WIDTH(8);CHECKED_WIDTH(16);CHECKED_WIDTH(32);CHECKED_WIDTH(64);
#define CHECKED_ROW(w) {CheckAdd##w,CheckSub##w,CheckMul##w,CheckDiv##w,CheckRem##w,CheckShl##w,CheckShr##w}
extern uint64_t CheckedStores(uint64_t,uint64_t,uint64_t) __asm__(BITS_PREFIX "CheckedStores");
extern uint64_t CheckedOrdered(uint64_t,uint64_t,uint64_t) __asm__(BITS_PREFIX "CheckedOrdered");
extern uint64_t CheckedReassign(uint64_t,uint64_t,uint64_t) __asm__(BITS_PREFIX "CheckedReassign");
extern uint64_t CheckedDiscards(uint64_t,uint64_t) __asm__(BITS_PREFIX "CheckedDiscards");
extern uint64_t CheckedBranch(uint64_t,uint64_t,uint64_t) __asm__(BITS_PREFIX "CheckedBranch");
extern double CheckedFloat(uint64_t,uint64_t) __asm__(BITS_PREFIX "CheckedFloat");
extern uint64_t CheckedLoop(uint64_t,uint64_t) __asm__(BITS_PREFIX "CheckedLoop");
extern double CheckedLive(uint64_t,uint64_t,uint64_t,double) __asm__(BITS_PREFIX "CheckedLive");
static uint64_t checked_expected(unsigned op,unsigned width,uint64_t a,uint64_t b,unsigned part)
{
	uint64_t mask=binary_mask(width),value=0,failed=0;a&=mask;b&=mask;
	__uint128_t wide;
	switch(op) {
	case 0:wide=(__uint128_t)a+b;value=(uint64_t)wide&mask;failed=wide>mask;break;
	case 1:value=(a-b)&mask;failed=a<b;break;
	case 2:wide=(__uint128_t)a*b;value=(uint64_t)wide&mask;failed=wide>mask;break;
	case 3:failed=b==0;value=b ? a/b : 0;break;
	case 4:failed=b==0;value=b ? a%b : 0;break;
	case 5:failed=b>=width;value=failed ? 0 : (a<<b)&mask;break;
	default:failed=b>=width;value=failed ? 0 : a>>b;break;
	}
	return part ? failed : value;
}
static int check_checked(uint64_t a,uint64_t b)
{
	static uint64_t (*const functions[4][7])(uint64_t,uint64_t,uint64_t)={CHECKED_ROW(8),CHECKED_ROW(16),CHECKED_ROW(32),CHECKED_ROW(64)};
	unsigned widths[]={8,16,32,64};
	for(unsigned w=0;w<4;w++) for(unsigned op=0;op<7;op++) for(unsigned part=0;part<2;part++) {
		uint64_t expected=checked_expected(op,widths[w],a,b,part),actual=functions[w][op](a,b,part);
		if(expected!=actual) { fprintf(stderr,"checked lane failure: op=%u width=%u part=%u a=%016llx b=%016llx expected=%016llx actual=%016llx\n",op,widths[w],part,(unsigned long long)a,(unsigned long long)b,(unsigned long long)expected,(unsigned long long)actual);return 1; }
	}
	for(unsigned part=0;part<2;part++) {
		if(CheckedStores(a,b,part)!=checked_expected(2,64,a,b,part) || CheckedOrdered(a,b,part)!=checked_expected(3,8,a,b,part) || CheckedReassign(a,b,part)!=checked_expected(0,64,a,b,part)) goto store_failure;
		unsigned op=part ? 0 : 2;
		if(CheckedBranch(a,b,part)!=checked_expected(op,16,a,b,0)+65536*checked_expected(op,16,a,b,1)) goto store_failure;
	}
	if(CheckedDiscards(a,b)!=checked_expected(1,8,a,b,0)+256*checked_expected(1,8,a,b,1)) goto store_failure;
	double expected=(double)(a-b)+(a<b ? 1024.0 : 0);
	if(CheckedFloat(a,b)!=expected) goto store_failure;
	uint64_t loop=a,failures=0;
	for(unsigned i=0;i<3;i++) { failures+=checked_expected(0,8,loop,b,1);loop=checked_expected(0,8,loop,b,0); }
	if(CheckedLoop(a,b)!=loop+256*failures) goto store_failure;
	expected=2.5+(double)UINT64_C(0x123456789abcdef)+(double)checked_expected(2,64,a,b,0)+(double)checked_expected(2,64,a,b,1);
	if(CheckedLive(a,b,UINT64_C(0x123456789abcdef),2.5)!=expected) goto store_failure;
	return 0;
store_failure:
	fprintf(stderr,"checked lane binding, conversion, discard or operand order failure: a=%016llx b=%016llx\n",(unsigned long long)a,(unsigned long long)b);return 1;
}
static int check_checked_lanes(void)
{
	uint64_t values[]={0,1,2,7,8,15,16,31,32,63,64,127,128,255,256,257,65535,65536,UINT64_C(0xffffffff),UINT64_C(0x100000000),UINT64_C(0x7fffffffffffffff),UINT64_C(0x8000000000000000),UINT64_MAX};
	for(unsigned i=0;i<sizeof values/sizeof values[0];i++) for(unsigned j=0;j<sizeof values/sizeof values[0];j++) if(check_checked(values[i],values[j])) return 1;
	uint64_t state=UINT64_C(0x123456789abcdef);
	for(unsigned i=0;i<1024;i++) { state^=state<<13;state^=state>>7;state^=state<<17;if(check_checked(state,state>>27)) return 1; }
	puts("28 checked lanes: independent value/flag oracle, binding identities, conversion and evaluation order pass");return 0;
}

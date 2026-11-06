#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <math.h>
#include <fenv.h>
#include <limits.h>
#ifdef __APPLE__
#define ASM_PREFIX "_"
#else
#define ASM_PREFIX ""
#endif
#define DECL(result,name,args) \
extern result legacy_##name args __asm__(ASM_PREFIX "legacy." #name); \
extern result local_##name args __asm__(ASM_PREFIX "local." #name); \
extern result registers_##name args __asm__(ASM_PREFIX "registers." #name)
DECL(uint64_t,Immediate,(uint64_t)); DECL(uint64_t,Shifts,(uint64_t));
DECL(uint64_t,Pressure,(uint64_t)); DECL(uint64_t,Across,(uint64_t)); DECL(uint64_t,Order,(uint64_t));
DECL(int64_t,Branch,(int64_t,int64_t)); DECL(int64_t,FPBranch,(double,double));
DECL(double,FPCallConstants,(double)); DECL(double,FPPressure,(double)); DECL(double,FP,(double,double)); DECL(double,Round,(double,double)); DECL(double,FPAcross,(double));
DECL(uint64_t,Cycle,(uint64_t,uint64_t,uint64_t,uint64_t,uint64_t,uint64_t));
DECL(double,FPCycle,(double,double,double,double));
DECL(int64_t,Countdown,(int64_t,int64_t)); DECL(int64_t,CountdownCounter,(int64_t));
DECL(uint64_t,UnsignedCountdown,(uint64_t,uint64_t)); DECL(uint64_t,UnsignedCountdownCounter,(uint64_t));
DECL(int64_t,CountdownReverse,(int64_t)); DECL(int64_t,CountdownStep,(int64_t));
DECL(int64_t,CountdownBound,(int64_t)); DECL(int64_t,CountdownTail,(int64_t));
DECL(int64_t,CountdownAlias,(int64_t)); DECL(int8_t,CountdownNarrow,(int64_t));
DECL(int64_t,ArgI8,(int8_t)); DECL(int64_t,CallI8,(int8_t));
DECL(int64_t,ArgI16,(int16_t)); DECL(int64_t,CallI16,(int16_t));
DECL(int64_t,ArgI32,(int32_t)); DECL(int64_t,CallI32,(int32_t));
DECL(uint64_t,ArgU8,(uint8_t)); DECL(uint64_t,CallU8,(uint8_t));
DECL(uint64_t,ArgU16,(uint16_t)); DECL(uint64_t,CallU16,(uint16_t));
DECL(uint64_t,ArgU32,(uint32_t)); DECL(uint64_t,CallU32,(uint32_t));
DECL(int64_t,ArgStack,(int8_t,int16_t,int32_t,uint8_t,uint16_t,uint32_t,int8_t,uint16_t));
DECL(uint64_t,CallWideU8,(uint8_t,uint8_t));
DECL(int64_t,Ascending,(int64_t,int64_t));
DECL(int64_t,AscendingBody,(int64_t,int64_t));
DECL(int64_t,AscendingShadow,(int64_t,int64_t));
DECL(int64_t,AscendingOne,(int64_t,int64_t));
DECL(int64_t,AscendingMax,(int64_t,int64_t));
DECL(uint64_t,AscendingUnsigned,(uint64_t,uint64_t));
DECL(uint64_t,AscendingUnsignedBody,(uint64_t,uint64_t));
DECL(uint64_t,AscendingUnsignedShadow,(uint64_t,uint64_t));
DECL(int64_t,AscendingStart,(int64_t));
DECL(int64_t,AscendingStep,(int64_t));
DECL(int64_t,AscendingExtra,(int64_t));
DECL(int64_t,AscendingLimit,(int64_t));
DECL(int64_t,AscendingIndex,(int64_t));
DECL(int64_t,AscendingShadowIndex,(int64_t));
static int fail(const char *name) { fprintf(stderr,"pipeline mismatch: %s\n",name); return 1; }
static uint64_t bits(double value) { uint64_t b; memcpy(&b,&value,8); return b; }
#define SAME(name,args) do { uint64_t want=(uint64_t)legacy_##name args; if ((uint64_t)local_##name args!=want || (uint64_t)registers_##name args!=want) return fail(#name); } while(0)
#define FP_SAME(name,args) do { \
	feclearexcept(FE_ALL_EXCEPT); uint64_t want=bits(legacy_##name args); int flags=fetestexcept(FE_ALL_EXCEPT); \
	feclearexcept(FE_ALL_EXCEPT); uint64_t got=bits(local_##name args); int got_flags=fetestexcept(FE_ALL_EXCEPT); \
	if (got!=want || got_flags!=flags) return fail(#name " local result/flags"); \
	feclearexcept(FE_ALL_EXCEPT); got=bits(registers_##name args); got_flags=fetestexcept(FE_ALL_EXCEPT); \
	if (got!=want || got_flags!=flags) return fail(#name " registers result/flags"); \
} while(0)
#ifdef PIPELINE_INTERPOSITION
extern uint64_t pipeline_order;
typedef int64_t (*narrow_stack_fn)(int8_t,int16_t,int32_t,uint8_t,uint16_t,uint32_t,int8_t,uint16_t);
extern int64_t pipeline_stack_probe(narrow_stack_fn);
#define ORDER(prefix) do { pipeline_order=0; (void)prefix##_Order(0); if (pipeline_order!=123456) return fail("left-to-right call order"); } while(0)
#endif
#ifdef PIPELINE_INTERPOSITION
#define NARROW_RESULT(input) UINT64_C(0xfedcba98fffffffd)
#else
#define NARROW_RESULT(input) (input)
#endif
#define CHECK_NARROW(suffix,type) do { \
 type input=(type)values[i]; SAME(Arg##suffix,(input)); SAME(Call##suffix,(input)); \
 if((uint64_t)registers_Arg##suffix(input)!=(uint64_t)input || \
    (uint64_t)registers_Call##suffix(input)!=(uint64_t)(type)NARROW_RESULT(input))return fail("narrow " #suffix " C boundary"); \
} while(0)
static int narrow_checks(void)
{
 SAME(CallWideU8,(250,250)); if(registers_CallWideU8(250,250)!=244)return fail("public narrow argument expression");
 const uint64_t values[]={0,1,127,128,255,256,32767,32768,65535,65536,UINT32_MAX,UINT64_C(1)<<31,UINT64_MAX-2,UINT64_MAX};
 for(unsigned i=0;i<sizeof values/sizeof *values;i++) {
  CHECK_NARROW(I8,int8_t); CHECK_NARROW(I16,int16_t); CHECK_NARROW(I32,int32_t);
  CHECK_NARROW(U8,uint8_t); CHECK_NARROW(U16,uint16_t); CHECK_NARROW(U32,uint32_t);
  int8_t a=(int8_t)values[i],g=(int8_t)(values[i]^127); int16_t b=(int16_t)(values[i]^12345); int32_t c=(int32_t)values[i];
  uint8_t d=(uint8_t)values[i]; uint16_t e=(uint16_t)values[i],h=(uint16_t)(values[i]^65535); uint32_t f=(uint32_t)values[i];
  SAME(ArgStack,(a,b,c,d,e,f,g,h));
  if(registers_ArgStack(a,b,c,d,e,f,g,h)!=(int64_t)a+b+c+d+e+f+g+h)return fail("narrow stack arguments");
 }
#ifdef PIPELINE_INTERPOSITION
 if(pipeline_stack_probe(legacy_ArgStack)!=INT64_C(2000098773) || pipeline_stack_probe(local_ArgStack)!=INT64_C(2000098773) || pipeline_stack_probe(registers_ArgStack)!=INT64_C(2000098773))return fail("noncanonical narrow stack slots");
#endif
 return 0;
}
static int ascending_checks(void)
{
 const uint64_t seeds[]={0,UINT64_MAX,UINT64_C(1)<<63};
 for(int64_t n=-3;n<=128;n++) {
  uint64_t sum=0,shadow=0,one=0,large=0,start=0,step=0,extra=0,changed=0;
  for(int64_t i=0;i<n;i++) {sum+=(uint64_t)i;shadow+=(uint64_t)i+10;one+=(uint64_t)i+1;large+=(uint64_t)i+INT64_MAX;extra+=(uint64_t)i+1;}
  for(int64_t i=1;i<n;i++)start+=(uint64_t)i+10;
  for(int64_t i=0;i<n;i+=2)step+=(uint64_t)i;
  for(int64_t i=0,end=n;i<end;i++,end--)changed+=(uint64_t)i;
  SAME(AscendingStart,(n));SAME(AscendingStep,(n));SAME(AscendingExtra,(n));SAME(AscendingLimit,(n));SAME(AscendingIndex,(n));SAME(AscendingShadowIndex,(n));
  if((uint64_t)registers_AscendingStart(n)!=start || (uint64_t)registers_AscendingStep(n)!=step || (uint64_t)registers_AscendingExtra(n)!=extra || (uint64_t)registers_AscendingLimit(n)!=changed)return fail("ascending near-miss oracle");
  if(registers_AscendingIndex(n)!=(n>0?n:0) || registers_AscendingShadowIndex(n)!=(n>0?n:0))return fail("ascending final index and shadow identities");
  for(unsigned j=0;j<sizeof seeds/sizeof *seeds;j++) {
   int64_t seed=(int64_t)seeds[j];SAME(Ascending,(n,seed));SAME(AscendingBody,(n,seed));SAME(AscendingShadow,(n,seed));SAME(AscendingOne,(n,seed));SAME(AscendingMax,(n,seed));
   if((uint64_t)registers_Ascending(n,seed)!=seeds[j]+sum || (uint64_t)registers_AscendingBody(n,seed)!=seeds[j]+sum || (uint64_t)registers_AscendingShadow(n,seed)!=seeds[j]+shadow || (uint64_t)registers_AscendingOne(n,seed)!=seeds[j]+one || (uint64_t)registers_AscendingMax(n,seed)!=seeds[j]+large)return fail("ascending signed sum oracle");
   if(n>=0) {SAME(AscendingUnsigned,((uint64_t)n,seeds[j]));SAME(AscendingUnsignedBody,((uint64_t)n,seeds[j]));SAME(AscendingUnsignedShadow,((uint64_t)n,seeds[j]));if(registers_AscendingUnsigned((uint64_t)n,seeds[j])!=seeds[j]+sum || registers_AscendingUnsignedBody((uint64_t)n,seeds[j])!=seeds[j]+sum || registers_AscendingUnsignedShadow((uint64_t)n,seeds[j])!=seeds[j]+sum-(uint64_t)n)return fail("ascending unsigned sum oracle");}
  }
 }
 const uint64_t limits[]={UINT64_C(0x7fffffff),UINT64_C(0x100000000),INT64_MAX,UINT64_C(1)<<63,UINT64_MAX-1,UINT64_MAX};
 uint64_t state=UINT64_C(0x123456789abcdef);
 for(unsigned i=0;i<sizeof limits/sizeof *limits+64;i++) {
  state=state*UINT64_C(6364136223846793005)+1;uint64_t n=i<sizeof limits/sizeof *limits?limits[i]:state;
  uint64_t sum=(uint64_t)(((__uint128_t)n*(n-1))/2);
  for(unsigned j=0;j<sizeof seeds/sizeof *seeds;j++) {
   uint64_t seed=seeds[j];
   if(registers_AscendingUnsigned(n,seed)!=seed+sum || registers_AscendingUnsignedBody(n,seed)!=seed+sum || registers_AscendingUnsignedShadow(n,seed)!=seed+sum-n)return fail("full-width unsigned ascending oracle");
   int64_t sn=(int64_t)n;uint64_t want=seed+(sn>0?sum:0);
   if((uint64_t)registers_Ascending(sn,(int64_t)seed)!=want || (uint64_t)registers_AscendingBody(sn,(int64_t)seed)!=want || (uint64_t)registers_AscendingShadow(sn,(int64_t)seed)!=want+(sn>0?n*10:0) || (uint64_t)registers_AscendingOne(sn,(int64_t)seed)!=want+(sn>0?n:0) || (uint64_t)registers_AscendingMax(sn,(int64_t)seed)!=want+(sn>0?n*INT64_MAX:0))return fail("full-width signed ascending oracle");
   if(registers_AscendingIndex(sn)!=(sn>0?sn:0) || registers_AscendingShadowIndex(sn)!=(sn>0?sn:0))return fail("full-width final ascending index");
  }
 }
 return 0;
}
static int countdown_checks(void)
{
	const uint64_t seeds[]={0,UINT64_MAX,UINT64_C(1)<<63};
	for (int64_t n=-3;n<=128;n++) {
		uint64_t sum=0,reverse=0,step=0,bound=0,tail=0;
		for (int64_t i=n;i>0;i--) { sum+=(uint64_t)i; reverse+=(uint64_t)(i-1); tail+=(uint64_t)i+2; if(i>1)bound+=(uint64_t)i; }
		for (int64_t i=n;i>0;i-=2)step+=(uint64_t)i;
		uint8_t narrow_sum=0; for(int i=(int8_t)n;i>0;i--)narrow_sum+=(uint8_t)i;
		SAME(CountdownReverse,(n)); SAME(CountdownStep,(n)); SAME(CountdownBound,(n)); SAME(CountdownTail,(n)); SAME(CountdownNarrow,(n));
		if ((uint64_t)registers_CountdownReverse(n)!=reverse)return fail("countdown reversed order oracle");
		if ((uint64_t)registers_CountdownStep(n)!=step)return fail("countdown step oracle");
		if ((uint64_t)registers_CountdownBound(n)!=bound)return fail("countdown bound oracle");
		if ((uint64_t)registers_CountdownTail(n)!=tail)return fail("countdown extra statement oracle");
		if ((uint8_t)registers_CountdownNarrow((int8_t)n)!=narrow_sum)return fail("narrow countdown oracle");
		SAME(CountdownCounter,(n)); if(registers_CountdownCounter(n)!=(n>0?0:n))return fail("signed countdown final counter");
		for (unsigned s=0;s<sizeof seeds/sizeof *seeds;s++) {
			SAME(Countdown,(n,(int64_t)seeds[s]));
			if ((uint64_t)registers_Countdown(n,(int64_t)seeds[s])!=seeds[s]+sum)return fail("signed countdown wrapping oracle");
			if(n>=0) {
				SAME(UnsignedCountdown,((uint64_t)n,seeds[s])); SAME(UnsignedCountdownCounter,((uint64_t)n));
				if(registers_UnsignedCountdown((uint64_t)n,seeds[s])!=seeds[s]+sum || registers_UnsignedCountdownCounter((uint64_t)n)!=0)return fail("unsigned countdown oracle");
			}
		}
	}
	// Aliasing the counter is a different recurrence; avoid its infinite n=1.
	for (uint64_t n=2;n<=7;n++) {
		uint64_t want=n; while(want && !(want>>63))want=want*2-1;
		SAME(CountdownAlias,((int64_t)n)); if((uint64_t)registers_CountdownAlias((int64_t)n)!=want)return fail("aliased countdown recurrence");
	}
	// Huge bounds execute only the proven closed form, under the harness timeout.
	const uint64_t limits[]={UINT64_C(0x7fffffff),UINT64_C(0x100000000),INT64_MAX,UINT64_C(1)<<63,UINT64_MAX-1,UINT64_MAX};
	uint64_t state=UINT64_C(0x123456789abcdef);
	for(unsigned i=0;i<sizeof limits/sizeof *limits+64;i++) {
		state=state*UINT64_C(6364136223846793005)+1;
		uint64_t n=i<sizeof limits/sizeof *limits?limits[i]:state; uint64_t sum=(uint64_t)(((__uint128_t)n*((__uint128_t)n+1))/2);
		for(unsigned s=0;s<sizeof seeds/sizeof *seeds;s++) {
			if(registers_UnsignedCountdown(n,seeds[s])!=seeds[s]+sum || registers_UnsignedCountdownCounter(n)!=0)return fail("full-width unsigned countdown oracle");
			int64_t signed_n=(int64_t)n;
			uint64_t want=seeds[s]+(signed_n>0?sum:0);
			if((uint64_t)registers_Countdown(signed_n,(int64_t)seeds[s])!=want || registers_CountdownCounter(signed_n)!=(signed_n>0?0:signed_n))return fail("full-width signed countdown oracle");
		}
	}
	return 0;
}
int main(void)
{
	if(narrow_checks() || countdown_checks() || ascending_checks())return 1;
	const uint64_t integers[]={0,1,127,128,UINT32_MAX,INT64_MAX,UINT64_C(1)<<63,UINT64_MAX};
	for (unsigned i=0;i<sizeof integers/sizeof *integers;i++) {
		uint64_t a=integers[i]; SAME(Immediate,(a)); SAME(Shifts,(a)); SAME(Pressure,(a)); SAME(Across,(a)); SAME(Order,(a));
		SAME(Cycle,(a,a+1,a+2,a+3,a+4,a+5));
		for (unsigned j=0;j<sizeof integers/sizeof *integers;j++) SAME(Branch,((int64_t)a,(int64_t)integers[j]));
	}
	uint64_t nan_bits=UINT64_C(0x7ff0000000000001); double snan; memcpy(&snan,&nan_bits,8);
	const double values[]={0.0,-0.0,1.0,-1.0,0x1.000001p0,0x1p-1074,0x1p1023,INFINITY,-INFINITY,NAN,snan};
	const int modes[]={FE_TONEAREST,FE_DOWNWARD,FE_UPWARD,FE_TOWARDZERO};
	unsigned tested_modes=0;
	for (unsigned m=0;m<sizeof modes/sizeof *modes;m++) {
		if (fesetround(modes[m])) continue;
		tested_modes++;
		for (unsigned i=0;i<sizeof values/sizeof *values;i++) {
			double a=values[i]; FP_SAME(FPCallConstants,(a)); FP_SAME(FPPressure,(a)); FP_SAME(FPAcross,(a)); FP_SAME(FPCycle,(a,0.5,0.25,0.125));
			for (unsigned j=0;j<sizeof values/sizeof *values;j++) {
				double b=values[j]; FP_SAME(FPBranch,(a,b)); FP_SAME(FP,(a,b)); FP_SAME(Round,(a,b));
			}
		}
	}
	if (!tested_modes) return fail("no supported rounding modes tested");
	#ifdef PIPELINE_INTERPOSITION
	ORDER(legacy); ORDER(local); ORDER(registers);
#endif
	fesetround(FE_TONEAREST); printf("AMD64 pipeline differential results and FP exception flags passed (%u rounding modes)\n",tested_modes); return 0;
}

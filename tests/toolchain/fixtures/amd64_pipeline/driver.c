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
#define ORDER(prefix) do { pipeline_order=0; (void)prefix##_Order(0); if (pipeline_order!=123456) return fail("left-to-right call order"); } while(0)
#endif
int main(void)
{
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

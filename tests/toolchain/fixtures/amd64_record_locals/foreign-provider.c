typedef __INT64_TYPE__ meh_i64; typedef signed char meh_i8; typedef _Bool meh_bool;
struct II { meh_i64 x,y; };struct SS { double x,y; };struct IS { meh_i64 x;double y; };struct SI { double x;meh_i64 y; };
struct BI { meh_i64 x,y,z; };struct BF { double x,y,z; };struct Nested { struct SI pair; };struct Flags { meh_bool a,b,c; };
struct II CII(struct II p) { return (struct II){p.x+p.y,p.x-p.y}; }
struct SS CSS(struct SS p) { return (struct SS){p.x+p.y,p.x-p.y}; }
struct IS CIS(struct IS p) { return (struct IS){p.x*2,p.y+1}; }
struct SI CSI(struct SI p) { return (struct SI){p.x+2,p.y*3}; }
struct BI CBI(struct BI p) { return (struct BI){p.x+p.y,p.y+p.z,p.z+p.x}; }
struct BF CBF(struct BF p) { return (struct BF){p.x+p.y,p.y+p.z,p.z+p.x}; }
struct Nested CNested(struct Nested p) { return (struct Nested){{p.pair.x+1,p.pair.y*2}}; }
struct Flags CFlags(struct Flags p) { return (struct Flags){!p.a,!p.b,!p.c}; }
meh_i64 CGP(meh_i64 a,meh_i64 b,meh_i64 c,meh_i64 d,meh_i64 e,struct II p,meh_i64 last) { return a+2*b+3*c+5*d+7*e+11*p.x+13*p.y+17*last; }
double CFP(double a,double b,double c,double d,double e,double f,double g,struct SS p,double last) { return a+2*b+3*c+5*d+7*e+11*f+13*g+17*p.x+19*p.y+23*last; }
struct BI CResult(meh_i64 a,meh_i64 b,meh_i64 c,meh_i64 d,struct II p,meh_i64 last) { return (struct BI){a+2*b+3*c+5*d+7*p.x+11*p.y+17*last,last,p.x+p.y}; }
meh_i8 CSigned(struct II p) { return (meh_i8)(p.x-p.y); }
meh_bool CBool(struct II p) { return p.x<p.y; }
unsigned short CUnsigned(struct II p) { return (unsigned short)(p.x+p.y); }
static meh_i64 order;
meh_i64 CNext(void) { return ++order; }
void CReset(void) { order=0; }
meh_i64 COrder(meh_i64 a,struct II p,meh_i64 b) { return a+2*p.x+3*p.y+9*b; }
int CScalar(meh_i64 p) { return (int)(p+1); }
double CScalarFP(double p) { return p*3; }
struct Narrow { meh_i64 signed_value; __UINT64_TYPE__ unsigned_value; double value; meh_bool flag; };
struct Narrow CNarrow(struct Narrow p) { return (struct Narrow){p.signed_value-1,p.unsigned_value+1,p.value+0x1p-30,!p.flag}; }
double CGPMixed(meh_i64 a,meh_i64 b,meh_i64 c,meh_i64 d,meh_i64 e,meh_i64 f,struct IS p,double last)
{ return a+2*b+3*c+5*d+7*e+11*f+17*p.x+19*p.y+23*last; }
double CFPMixed(double a,double b,double c,double d,double e,double f,double g,double h,struct SI p,meh_i64 last)
{ return a+2*b+3*c+5*d+7*e+11*f+13*g+17*h+19*p.x+23*p.y+29*last; }
/* Exercise live Meh values across an independent, fully clobbering C callee. */
#define CLEAR_GP(r) "xor %%" #r ",%%" #r "\n\t"
#define CLEAR_FP(r) "pxor %%" #r ",%%" #r "\n\t"
void CClobber(void)
{
	__asm__ volatile(
		CLEAR_GP(eax) CLEAR_GP(ecx) CLEAR_GP(edx) CLEAR_GP(esi) CLEAR_GP(edi)
		CLEAR_GP(r8d) CLEAR_GP(r9d) CLEAR_GP(r10d) CLEAR_GP(r11d)
		CLEAR_FP(xmm0) CLEAR_FP(xmm1) CLEAR_FP(xmm2) CLEAR_FP(xmm3)
		CLEAR_FP(xmm4) CLEAR_FP(xmm5) CLEAR_FP(xmm6) CLEAR_FP(xmm7)
		CLEAR_FP(xmm8) CLEAR_FP(xmm9) CLEAR_FP(xmm10) CLEAR_FP(xmm11)
		CLEAR_FP(xmm12) CLEAR_FP(xmm13) CLEAR_FP(xmm14) CLEAR_FP(xmm15)
		: : : "rax","rcx","rdx","rsi","rdi","r8","r9","r10","r11",
		"xmm0","xmm1","xmm2","xmm3","xmm4","xmm5","xmm6","xmm7",
		"xmm8","xmm9","xmm10","xmm11","xmm12","xmm13","xmm14","xmm15","cc");
}

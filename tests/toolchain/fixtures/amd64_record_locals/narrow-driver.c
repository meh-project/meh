#include <stdint.h>
#include <stdio.h>
#include <string.h>
extern int64_t Signed(int64_t,int64_t,int64_t,int64_t) __asm__("mehfn.Signed");
extern uint64_t Unsigned(uint64_t,uint64_t,int64_t,int64_t) __asm__("mehfn.Unsigned");
extern int64_t TemporarySigned(int64_t,int64_t) __asm__("mehfn.TemporarySigned");
extern uint64_t TemporaryUnsigned(uint64_t,int64_t) __asm__("mehfn.TemporaryUnsigned");
extern double Float(double,int64_t) __asm__("mehfn.Float");
extern double FromSigned(int64_t,_Bool) __asm__("mehfn.FromSigned");
extern double FromUnsigned(uint64_t,_Bool) __asm__("mehfn.FromUnsigned");
extern int64_t Intermediate(int64_t) __asm__("mehfn.Intermediate");
extern int64_t Count(void) __asm__("mehfn.Count");
extern int64_t Defaults(void) __asm__("mehfn.Defaults");
extern int64_t Loop(int64_t,int64_t) __asm__("mehfn.Loop");
static uint64_t mask(unsigned width) { return (UINT64_C(1)<<width)-1; }
static int64_t signed_value(uint64_t raw,unsigned width)
{
	uint64_t value=raw&mask(width);
	return value&(UINT64_C(1)<<(width-1)) ? -(int64_t)((~value&mask(width))+1) : (int64_t)value;
}
static uint64_t bits(double value) { uint64_t result;memcpy(&result,&value,sizeof result);return result; }
int main(void)
{
	const uint64_t values[]={0,1,127,128,255,256,32767,32768,65535,65536,
		UINT64_C(0x7fffffff),UINT64_C(0x80000000),UINT64_C(0xffffffff),UINT64_C(0x100000000),
		UINT64_C(0x7fffffffffffffff),UINT64_C(0x8000000000000000),UINT64_MAX,UINT64_C(0xfedcba9876543210)};
	const unsigned widths[]={8,16,32};
	for (unsigned i=0;i<sizeof values/sizeof *values;i++) for (unsigned j=0;j<sizeof values/sizeof *values;j++) {
		int64_t seed,step;memcpy(&seed,&values[i],sizeof seed);memcpy(&step,&values[j],sizeof step);
		for (unsigned w=0;w<sizeof widths/sizeof *widths;w++) {
			unsigned width=widths[w];
			for (int64_t mode=0;mode<=4;mode++) {
				uint64_t raw=(mode==1 ? values[j] : values[i])+1;
				if (mode==2 || mode==4) raw=values[i]+1+values[j];
				int64_t expected=signed_value(raw,width);
				if (Signed(seed,step,width,mode)!=expected) { fprintf(stderr,"signed field: %u/%u/%u/%lld\n",i,j,width,(long long)mode);return 1; }
				raw=(mode==1 ? values[j] : values[i])+1;
				if (mode==2 || mode==4) raw=values[i]+1+values[j];
				if (Unsigned(values[i],values[j],width,mode)!=(raw&mask(width))) { fprintf(stderr,"unsigned field: %u/%u/%u/%lld\n",i,j,width,(long long)mode);return 2; }
			}
		}
	}
	for (unsigned i=0;i<sizeof values/sizeof *values;i++) {
		int64_t seed;memcpy(&seed,&values[i],sizeof seed);
		for (unsigned w=0;w<sizeof widths/sizeof *widths;w++) {
			if (TemporarySigned(seed,widths[w])!=signed_value(values[i]+1,widths[w]) || Count()!=1) return 3;
			if (TemporaryUnsigned(values[i],widths[w])!=((values[i]+1)&mask(widths[w])) || Count()!=1) return 4;
		}
		if (Intermediate(seed)!=signed_value(values[i],8)+256) return 5;
		for (int assign=0;assign<=1;assign++) if (FromSigned(seed,assign)!=(double)seed || FromUnsigned(values[i],assign)!=(double)values[i]) return 6;
	}
	const uint64_t doubles[]={0,UINT64_C(0x8000000000000000),UINT64_C(0x3ff0000000000001),UINT64_C(0xbff0000000000001),
		UINT64_C(0x3ff0000010000000),UINT64_C(0x3ff0000030000000),UINT64_C(0x3810000000000000),UINT64_C(0x3690000000000000),
		UINT64_C(0x47f0000000000000),UINT64_C(0x7ff0000000000000),UINT64_C(0xfff0000000000000),UINT64_C(0x7ff8000000001234)};
	for (unsigned i=0;i<sizeof doubles/sizeof *doubles;i++) {
		double input;memcpy(&input,&doubles[i],sizeof input);
		for (int64_t mode=0;mode<=6;mode++) {
			double expected=input;
			if (mode==2) expected=input+input;
			if (mode==3 || mode==5) expected=(double)(float)input;
			if (bits(Float(input,mode))!=bits(expected)) { fprintf(stderr,"float field: %u/%lld\n",i,(long long)mode);return 7; }
		}
	}
	for (int64_t seed=-257;seed<=257;seed+=19) for (int64_t count=0;count<=64;count++) {
		int64_t s=signed_value((uint64_t)seed,8);uint64_t u=(uint64_t)seed&mask(16);
		for (int64_t i=0;i<count;i++) { s=signed_value((uint64_t)s+19,8);u=(u+65535)&mask(16); }
		if (Loop(seed,count)!=s+(int64_t)u) return 8;
	}
	if (Defaults()!=0) return 9;
	puts("Narrow record fields: every width, wrap/store/copy/rebuild, calls, widened floats and explicit rounding pass");
	return 0;
}

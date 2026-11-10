#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <limits.h>
#define DECL(type,name,args) extern type name args __asm__("mehfn." #name)
DECL(int64_t,Defaults,(void)); DECL(int64_t,Values,(int64_t));
DECL(int64_t,Rebuild,(int64_t)); DECL(int64_t,Ordered,(int64_t));
DECL(int64_t,Identity,(int64_t)); DECL(uint64_t,Word,(uint64_t));
DECL(double,Double,(double)); DECL(int64_t,Merge,(bool,int64_t));
DECL(int64_t,AcrossCalls,(int64_t,int64_t)); DECL(double,AcrossDouble,(double));
#define CHECK(test) do { if (!(test)) { fprintf(stderr,"record check failed at line %d\n",__LINE__);return 1; } } while (0)
int main(void)
{
	CHECK(Defaults()==0);
	static const int64_t seeds[]={INT64_MIN,-100,-1,0,1,200,INT64_MAX};
	for (size_t n=0;n<sizeof seeds/sizeof seeds[0];n++) {
		int64_t seed=seeds[n];
		CHECK(Identity(seed)==seed && Word((uint64_t)seed)==(uint64_t)seed);
		CHECK(Rebuild(seed)==0 && Ordered(seed)==0);
		CHECK(Merge(false,seed)==2 && Merge(true,seed)==1);
	}
	for (int64_t seed=-100;seed<=200;seed+=17) CHECK(Values(seed)==0);
	for (int64_t seed=-100;seed<=200;seed+=17) for (int64_t count=0;count<=12;count++) {
		int64_t expected=seed+17+count;for (int64_t i=0;i<count;i++) expected+=17+i;
		CHECK(AcrossCalls(seed,count)==expected);
	}
	static const uint64_t bits[]={0,UINT64_C(0x8000000000000000),UINT64_C(0x3ff8000000000000),UINT64_C(0x7ff0000000000000),UINT64_C(0x7ff8123456789abc)};
	for (size_t n=0;n<sizeof bits/sizeof bits[0];n++) {
		double input;uint64_t output;memcpy(&input,&bits[n],8);double value=Double(input);memcpy(&output,&value,8);CHECK(output==bits[n]);
		value=AcrossDouble(input);memcpy(&output,&value,8);CHECK(output==bits[n]);
	}
	puts("Record locals: zero defaults, independent copies, reconstruction, initializer order, branch merges and scalar boundaries pass");
	return 0;
}

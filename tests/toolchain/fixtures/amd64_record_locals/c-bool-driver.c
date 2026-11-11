#include <stdint.h>
#include <stdio.h>
#include <string.h>
extern _Bool Floating(double,double,int64_t) __asm__("mehfn.Floating");
int main(void)
{
	const uint64_t doubles[]={0,UINT64_C(0x8000000000000000),UINT64_C(0x3ff0000000000000),UINT64_C(0x3ff0000000000001),UINT64_C(0xbff0000000000000),UINT64_C(0x7ff0000000000000),UINT64_C(0xfff0000000000000),UINT64_C(0x7ff8000000001234)};
	for (unsigned i=0;i<sizeof doubles/sizeof *doubles;i++) for (unsigned j=0;j<sizeof doubles/sizeof *doubles;j++) {
		double a,b;memcpy(&a,&doubles[i],sizeof a);memcpy(&b,&doubles[j],sizeof b);
		for (int64_t mode=0;mode<=4;mode++) {
			int expected=a==b && (float)a==(float)b;
			if (mode==1) expected=a==a && (float)a==(float)a;
			if (mode==2) expected=!(a==a && (float)a==(float)a);
			if (mode==3) expected=a==b && (float)a==(float)a;
			if (mode==4) expected=a==a && (float)a==(float)b;
			_Bool actual=Floating(a,b,mode);
			unsigned char byte;memcpy(&byte,&actual,sizeof byte);
			if (byte!=expected) {
				fprintf(stderr,"C boolean: %u/%u/%lld got %u expected %d\n",i,j,(long long)mode,byte,expected);return 1;
			}
		}
	}
	puts("C boolean: direct results are canonical across NaNs, zeros and comparisons");return 0;
}

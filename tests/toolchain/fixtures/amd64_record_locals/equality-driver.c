#include <stdint.h>
#include <stdio.h>
#include <string.h>
extern int64_t Values(int64_t,int64_t,uint64_t,uint64_t,_Bool,int64_t) __asm__("mehfn.Values");
extern int64_t Floating(double,double,int64_t) __asm__("mehfn.Floating");
extern int64_t Widened(double,double) __asm__("mehfn.Widened");
extern int64_t LocalTemporary(int64_t) __asm__("mehfn.LocalTemporary");
extern int64_t Defaults(void) __asm__("mehfn.Defaults");
extern int64_t Ordered(int64_t) __asm__("mehfn.Ordered");
extern int64_t Nested(int64_t) __asm__("mehfn.Nested");
extern int64_t Lazy(_Bool) __asm__("mehfn.Lazy");
extern int64_t ReadSeen(void) __asm__("mehfn.ReadSeen");
int main(void)
{
	const uint64_t words[]={0,1,127,128,255,256,65535,65536,UINT64_C(0x100000000),UINT64_C(0x8000000000000000),UINT64_MAX};
	for (unsigned i=0;i<sizeof words/sizeof *words;i++) for (unsigned j=0;j<sizeof words/sizeof *words;j++) {
		int64_t a,b;memcpy(&a,&words[i],sizeof a);memcpy(&b,&words[j],sizeof b);
		for (int flag=0;flag<=1;flag++) for (int64_t mode=0;mode<=7;mode++) {
			uint64_t countB=(words[j]+(mode==2))&65535;
			int equal=((words[i]+1)&255)==((words[j]+1+(mode==7))&255) && (words[i]&65535)==countB && words[i]==words[j] && mode!=1 && mode!=3 && mode!=4;
			if (mode==5 || mode==6) equal=1;
			int64_t expected=flag+(equal?1:3),actual=Values(a,b,words[i],words[j],flag,mode);
			if (actual!=expected) { fprintf(stderr,"record values: %u/%u/%d/%lld got %lld expected %lld\n",i,j,flag,(long long)mode,(long long)actual,(long long)expected);return 1; }
		}
		/* Keep narrow fields equal while changing only the full word. */
		if (Values(a,a,words[i],words[j],1,0)!=(words[i]==words[j]?2:4)) return 2;
	}
	const uint64_t doubles[]={0,UINT64_C(0x8000000000000000),UINT64_C(0x3ff0000000000000),UINT64_C(0x3ff0000000000001),UINT64_C(0xbff0000000000000),UINT64_C(0x7ff0000000000000),UINT64_C(0xfff0000000000000),UINT64_C(0x7ff8000000001234),UINT64_C(0x7ff8000000005678)};
	for (unsigned i=0;i<sizeof doubles/sizeof *doubles;i++) for (unsigned j=0;j<sizeof doubles/sizeof *doubles;j++) {
		double a,b;memcpy(&a,&doubles[i],sizeof a);memcpy(&b,&doubles[j],sizeof b);
		for (int64_t mode=0;mode<=4;mode++) {
			int expected=a==b && (float)a==(float)b;
			if (mode==1) expected=a==a && (float)a==(float)a;
			if (mode==2) expected=!(a==a && (float)a==(float)a);
			if (mode==3) expected=a==b && (float)a==(float)a;
			if (mode==4) expected=a==a && (float)a==(float)b;
			if (Floating(a,b,mode)!=expected) { fprintf(stderr,"record floats: %u/%u/%lld\n",i,j,(long long)mode);return 3; }
		}
		if (Widened(a,b)!=(a==b)) return 4;
	}
	for (unsigned i=0;i<sizeof words/sizeof *words;i++) {
		int64_t seed;memcpy(&seed,&words[i],sizeof seed);
		if (!LocalTemporary(seed) || Ordered(seed)!=0 || !Nested(seed) || ReadSeen()!=12345) return 5;
	}
	if (!Defaults() || Lazy(0)!=0 || Lazy(1)!=12) return 6;
	puts("Record equality: fields, narrow boundaries, NaNs/zeros, copies, operand order and nested staging pass");return 0;
}

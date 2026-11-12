#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <stddef.h>
#include <stdalign.h>
#include <stdatomic.h>
#include <stdlib.h>

/* LLVM's minimal-mode record values use the documented bounded bump allocator
 * and no-op free. Native basic-mode images link without any heap provider.
 * Both objects run the same record operations and scalar controls below. */
static alignas(16) unsigned char arena[1024*1024];
static _Atomic size_t cursor;
uint64_t runtime_alloc(int64_t size) __asm__("mehfn.runtimeRawAlloc");
void runtime_free(uint64_t address) __asm__("mehfn.runtimeRawFree");
uint64_t runtime_alloc(int64_t size)
{
	if (size<0 || (uint64_t)size>sizeof arena-15) abort();
	size_t bytes=((size_t)size+15)&~(size_t)15;
	if (!bytes) bytes=16;
	size_t previous=atomic_load(&cursor);
	for (;;) {
		if (previous>sizeof arena-bytes) abort();
		if (atomic_compare_exchange_weak(&cursor,&previous,previous+bytes)) return (uint64_t)(uintptr_t)(arena+previous);
	}
}
void runtime_free(uint64_t address) { (void)address; }
#define DECL(result,name,args) extern result name args __asm__("mehfn." #name)
DECL(int64_t,Copies,(int64_t));
DECL(int64_t,Rebuild,(int64_t));
DECL(int64_t,Order,(int64_t));
DECL(int64_t,Temporary,(int64_t));
DECL(int64_t,CompareOrder,(int64_t));
DECL(int64_t,Merge,(_Bool,int64_t));
DECL(_Bool,Floating,(double,double,int64_t));
int main(void)
{
	const int64_t integers[]={INT64_MIN,-65537,-32769,-32768,-129,-1,0,1,127,128,255,256,32767,32768,65537,INT64_MAX};
	for (unsigned i=0;i<sizeof integers/sizeof *integers;i++) {
		int64_t value=integers[i];
		if (Copies(value) || Rebuild(value) || Temporary(value) || CompareOrder(value)) return 1;
		/* Order adds one before narrowing; avoid signed source overflow. */
		if (value!=INT64_MAX && Order(value)) return 2;
		for (int flag=0;flag<2;flag++) if (Merge(flag,value)!=(int16_t)value) return 3;
	}
	const uint64_t bits[]={0,UINT64_C(0x8000000000000000),UINT64_C(0x3fb999999999999a),UINT64_C(0x3fb999999999999b),UINT64_C(0xbff0000000000000),UINT64_C(0x7ff0000000000000),UINT64_C(0xfff0000000000000),UINT64_C(0x7ff8000000001234)};
	for (unsigned i=0;i<sizeof bits/sizeof *bits;i++) for (unsigned j=0;j<sizeof bits/sizeof *bits;j++) {
		double a,b;memcpy(&a,&bits[i],sizeof a);memcpy(&b,&bits[j],sizeof b);
		for (int64_t mode=0;mode<4;mode++) {
			int expected=a==b;
			if (mode==1) expected=a==a;
			if (mode==2) expected=!(a==a);
			_Bool result=Floating(a,b,mode);
			unsigned char byte;memcpy(&byte,&result,sizeof byte);
			if (byte!=expected) { fprintf(stderr,"nested floats %u/%u/%lld: got %u expected %d\n",i,j,(long long)mode,byte,expected);return 4; }
		}
	}
	puts("Nested records: copies, reconstruction, projections, evaluation order, equality and C scalar boundaries passed");return 0;
}

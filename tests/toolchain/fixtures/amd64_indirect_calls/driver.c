#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#define DECL(result,name,args) extern result name args __asm__("mehfn." #name)
DECL(void,Invoke,(uintptr_t,uintptr_t));
DECL(int64_t,Odd,(uintptr_t,uintptr_t,int64_t));
DECL(uint64_t,Ordered,(uintptr_t,uintptr_t));
DECL(double,Live,(uintptr_t,uintptr_t,int64_t,double,bool));
DECL(uint64_t,Loop,(uintptr_t,uintptr_t,int64_t));
DECL(void,MehCallback,(uintptr_t));
DECL(int64_t,KernelMain,(void));
extern void ClobberCallback(uint64_t *);
static const uint64_t mask=UINT64_C(0x8000000000001001);
static void CCallback(uint64_t *p) { p[0]^=mask; p[1]++; p[2]=p[2]*10+3; }
#define CHECK(test) do { if (!(test)) { fprintf(stderr,"callback check failed: line %d\n",__LINE__);return 1; } } while (0)
int main(void)
{
	uintptr_t callbacks[]={(uintptr_t)ClobberCallback,(uintptr_t)CCallback,(uintptr_t)MehCallback};
	for (unsigned i=0;i<sizeof callbacks/sizeof callbacks[0];i++) {
		uint64_t state[4]={17,0,0,0}; uintptr_t address=(uintptr_t)state,callback=callbacks[i];
		Invoke(callback,address); CHECK(state[0]==(17^mask) && state[1]==1 && state[2]==3 && state[3]==0);
		CHECK(Odd(callback,address,INT64_MIN)==INT64_MIN && state[0]==17 && state[1]==2 && state[3]==0);
		state[2]=0; CHECK(Ordered(callback,address)==123 && state[1]==3 && state[3]==0);
		for (int flag=0;flag<2;flag++) {
			for (int64_t seed=-3;seed<8;seed+=10) {
				double expected=3.75+(flag ? 1.0 : -1.0)*(double)(seed*7+3);
				CHECK(Live(callback,address,seed,2.5,flag)==expected && state[3]==0);
			}
		}
		for (int64_t n=0;n<6;n++) {
			uint64_t before=state[1];CHECK(Loop(callback,address,n)==mask*(uint64_t)n);
			CHECK(state[1]==before+(uint64_t)n && state[3]==0);
		}
	}
	CHECK(KernelMain()==0);
	puts("Indirect callbacks: C/Meh targets, order, live values, loops and alignment pass");
	return 0;
}

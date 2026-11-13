#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#ifndef VALUE_PREFIX
#define VALUE_PREFIX "foreign."
#endif
_Alignas(16) unsigned char heap[65536] __asm__("__meh_heap_start");
__asm__(".globl __meh_heap_end\n.set __meh_heap_end, __meh_heap_start + 65536");
struct tiny { bool a,b,c; };
struct one { int64_t value; };
struct single { double value; };
struct pair { uint64_t first,second; };
struct mixed { int64_t number; double fraction; };
struct reverse { double fraction; uint64_t number; };
struct doubles { double first,second; };
struct big { uint64_t first,second,third; };
static uintptr_t start,end;
static unsigned cursor,frees,call;
static bool freed[4096];
static void fail(const char *message) { fprintf(stderr,"%s\n",message);abort(); }
static void observe(void)
{
 static const unsigned expected[]={0,1,2,3,4,5,6,7,8,9,10,10,11,13,14,16,17,17,17,18,19,20,21,21};
 if(call>=sizeof expected/sizeof *expected || frees!=expected[call++]) fail("C argument lifetime");
}
struct tiny CTiny(struct tiny p) { observe();return (struct tiny){!p.a,!p.b,p.c}; }
struct one COne(struct one p) { observe();p.value++;return p; }
struct single CSingle(struct single p) { observe();p.value*=2;return p; }
struct pair CPair(struct pair p) { observe();p.first+=2;p.second+=3;return p; }
struct mixed CMixed(struct mixed p) { observe();p.number++;p.fraction*=2;return p; }
struct reverse CReverse(struct reverse p) { observe();p.fraction*=2;p.number+=7;return p; }
struct doubles CDoubles(struct doubles p) { observe();p.first*=2;p.second*=3;return p; }
struct big CBig(struct big p) { observe();p.first+=3;p.second+=4;p.third+=5;return p; }
struct pair GPOverflow(uint64_t a,uint64_t b,uint64_t c,uint64_t d,uint64_t e,struct pair p,uint64_t last)
{ observe();uint64_t sum=a+b+c+d+e+last;p.first+=sum;p.second+=sum;return p; }
struct doubles FPOverflow(double a,double b,double c,double d,double e,double f,double g,double h,struct doubles p,uint64_t last)
{ observe();double sum=a+b+c+d+e+f+g+h+(double)last;p.first+=sum;p.second+=sum;return p; }
uint64_t Snapshot(struct pair p,uint64_t changed) { observe();if(changed!=100) fail("argument evaluation");return p.first; }
uint64_t Touch(uintptr_t address) { observe();((struct pair *)address)->first+=100;return 100; }
void CheckVoid(struct pair p) { observe();if(p.second+99!=p.first) fail("void call"); }
struct pair CView(struct pair p) { observe();return p; }
struct pair CFactory(uint64_t seed) { observe();return (struct pair){seed,seed+1}; }
double CFraction(struct pair p) { observe();return p.second==p.first+1 ? 1.25 : 0; }
int8_t CCode(struct pair p) { observe();return p.second==p.first+1 ? -128 : 0; }
bool CBool(struct pair p) { observe();return p.second==p.first+1; }
void End
(uintptr_t address) { end=address; }
uintptr_t allocate(uint64_t size) __asm__("mehfn.runtimeRawAlloc");
uintptr_t allocate(uint64_t size)
{
 if(size!=0 && size!=3 && size!=8 && size!=16 && size!=24) fail("allocation size");
 unsigned rounded=(unsigned)(size+15)&~15u;
 if(cursor+rounded>sizeof heap) fail("heap extent");
 uintptr_t result=(uintptr_t)(heap+cursor);cursor+=rounded;return result;
}
void raw_free(uintptr_t address) __asm__("mehfn.runtimeRawFree");
void raw_free(uintptr_t address)
{
 if(address<start || address>=(uintptr_t)(heap+sizeof heap) || (address-start)%16) fail("freed frame");
 unsigned index=(unsigned)((address-start)/16);
 if(freed[index]) fail("duplicate free");
 freed[index]=true;frees++;
 memset((void *)address,0xdd,16);
}
void nil_deref(uintptr_t file,int64_t line) __asm__("mehfn.nilDeref");
void nil_deref(uintptr_t file,int64_t line) { (void)file;(void)line;fail("nil dereference"); }
extern uint64_t Run(uint64_t) __asm__(VALUE_PREFIX "Run");
int main(void)
{
 for(unsigned seed=0;seed<32;seed++) {
  memset(heap,0xa5,sizeof heap);memset(freed,0,sizeof freed);frees=0;call=0;start=(uintptr_t)(heap+cursor);end=start;
  uint64_t result=Run(seed);
  if(result || call!=24 || frees!=40 || end-start!=672) {
   fprintf(stderr,"C records result=%llu frees=%u extent=%llu\n",(unsigned long long)result,frees,(unsigned long long)(end-start));return 1;
  }
  cursor=(unsigned)(end-(uintptr_t)heap);
 }
 puts("C value records: register/stack classification, widening, snapshots and cleanup pass");return 0;
}

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#ifndef VALUE_PREFIX
#define VALUE_PREFIX "values."
#endif
_Alignas(16) unsigned char heap[65536] __asm__("__meh_heap_start");
__asm__(".globl __meh_heap_end\n.set __meh_heap_end, __meh_heap_start + 65536");
struct point { bool flag; int64_t small; double single; uint64_t wide; };
_Static_assert(sizeof(struct point)==32,"record layout");
static uintptr_t start,end;
static unsigned block_size,expected,frees,cursor;
static bool freed[2048];
static void fail(void) { abort(); }
bool Verify(uintptr_t address,bool allocated,uint64_t wide,bool normal,bool stamped)
{
 const struct point *p=(void *)address;
 bool inside=address>=(uintptr_t)heap && address<(uintptr_t)(heap+sizeof heap);
 if(inside && address>=start && address<start+block_size*expected && freed[(address-start)/block_size]) return false;
 if(inside!=allocated || p->flag!=normal || p->small!=(normal ? -128 : 0) || p->single!=(normal ? 1.0000000000000002 : 0.0) || p->wide!=wide) return false;
 if(stamped) for(unsigned i=1;i<8;i++) if(((const unsigned char *)p)[i]!=0xa0+i) return false;
 return true;
}
void Stamp(uintptr_t address) { for(unsigned i=1;i<8;i++) ((unsigned char *)address)[i]=(unsigned char)(0xa0+i); }
bool VerifyTiny(uintptr_t address) { const unsigned char *p=(void *)address;return p[0]==1 && p[1]==0 && p[2]==1; }
void End(uintptr_t address) { end=address; }
uintptr_t allocate(uint64_t size) __asm__("mehfn.runtimeRawAlloc");
uintptr_t allocate(uint64_t size)
{
 if(size!=0 && size!=3 && size!=32) fail();
 unsigned rounded=(unsigned)(size+15)&~15u;
 if(cursor+rounded>sizeof heap) fail();
 uintptr_t result=(uintptr_t)(heap+cursor);cursor+=rounded;return result;
}
void raw_free(uintptr_t address) __asm__("mehfn.runtimeRawFree");
void raw_free(uintptr_t address)
{
 if(address<start || address>=start+block_size*expected || (address-start)%block_size) { fputs("freed borrowed/frame storage\n",stderr);fail(); }
 unsigned index=(unsigned)((address-start)/block_size);
 if(freed[index]) fail();
 freed[index]=true;frees++;
 for(unsigned i=0;i<block_size;i++) ((unsigned char *)address)[i]=0xdd;
}
void class_release(uintptr_t address,void (*destroy)(uintptr_t)) __asm__("mehfn.release");
void class_release(uintptr_t address,void (*destroy)(uintptr_t)) { (void)address;(void)destroy;fail(); }
void nil_deref(uintptr_t file,int64_t line) __asm__("mehfn.nilDeref");
void nil_deref(uintptr_t file,int64_t line) { (void)file;(void)line;fail(); }
extern uint64_t Run(uint64_t) __asm__(VALUE_PREFIX "Run");
extern uint64_t RunTiny(void) __asm__(VALUE_PREFIX "RunTiny");
static void begin(unsigned size,unsigned count)
{
 start=(uintptr_t)(heap+cursor);end=start;block_size=size;expected=count;frees=0;
 for(unsigned i=0;i<count;i++) freed[i]=false;
}
static void finish(uint64_t result)
{
 if(result || frees!=expected || end!=start+block_size*expected) {
  fprintf(stderr,"record result=%llu frees=%u/%u extent=%llu/%u\n",(unsigned long long)result,frees,expected,(unsigned long long)(end-start),block_size*expected);exit(1);
 }
 cursor=(unsigned)(end-(uintptr_t)heap);
}
int main(void)
{
 for(unsigned i=0;i<sizeof heap;i++) heap[i]=0xa5;
 for(unsigned seed=0;seed<32;seed++) {
  begin(32,32);finish(Run(seed));
  begin(16,7);finish(RunTiny());
 }
 puts("Value records: layout, independent copies, borrowed/owned calls, moves and exact heap lifetime pass");return 0;
}

#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#ifndef VALUE_PREFIX
#define VALUE_PREFIX "classes."
#endif
#ifndef RECORD_CLASS_REFERENCE
#define RECORD_CLASS_REFERENCE 0
#endif
#ifndef RECORD_CLASS_OVERRIDE
#define RECORD_CLASS_OVERRIDE 0
#endif
_Alignas(16) unsigned char heap[1048576] __asm__("__meh_heap_start");
__asm__(".globl __meh_heap_end\n.set __meh_heap_end, __meh_heap_start + 1048576");
struct box { int32_t refs; uint64_t value; };
struct floatbox { int32_t refs; double value; };
struct floatonly { struct floatbox *box; };
struct holder { struct box *first,*second; bool mark; };
struct wrap { struct holder holder; bool tail; };
struct only { struct box *box; };
struct mix { struct box *box; double scalar; };
struct reverse { double scalar; struct box *box; };
_Static_assert(sizeof(struct box)==16 && sizeof(struct holder)==24 && sizeof(struct wrap)==32,"class/C layouts");
static struct box permanent={INT32_MAX,99};
static unsigned seed,kind,cursor,count,allocated,frees;
static uintptr_t addresses[128],end;
static unsigned sizes[128];
static bool classes[128],freed[128];
static void fail(const char *message) { fprintf(stderr,"record classes seed=%u case=%u: %s\n",seed,kind,message);abort(); }
static unsigned index_of(uintptr_t address)
{
 for(unsigned i=0;i<count;i++) if(addresses[i]==address) return i;
 fail("address is not an allocation start");return 0;
}
bool RefBox(uintptr_t address,int64_t refs,uint64_t value)
{
 if(address==(uintptr_t)&permanent) return permanent.refs==refs && permanent.value==value;
 unsigned i=index_of(address);if(!classes[i] || freed[i]) fail("invalid class storage");
 const struct box *b=(void *)address;return b->refs==refs && b->value==value;
}
bool RefFloat(uintptr_t address,int64_t refs,double value)
{
 unsigned i=index_of(address);if(!classes[i] || freed[i]) fail("invalid floating class storage");
 const struct floatbox *b=(void *)address;return b->refs==refs && b->value==value;
}
bool Same
(uintptr_t first,uintptr_t second) { return first==second; }
uintptr_t Immortal(void) { return (uintptr_t)&permanent; }
void retain(uintptr_t address) __asm__("mehfn.retain");
void release(uintptr_t address,void (*destroy)(uintptr_t)) __asm__("mehfn.release");
#if RECORD_CLASS_REFERENCE || RECORD_CLASS_OVERRIDE
void retain(uintptr_t address)
{
 if(address && ((struct box *)address)->refs!=INT32_MAX) {
  unsigned i=index_of(address);if(!classes[i] || freed[i] || ((struct box *)address)->refs<=0) fail("retain dead class");
  __atomic_add_fetch(&((struct box *)address)->refs,1,__ATOMIC_SEQ_CST);
 }
 __asm__ volatile("mov $17,%%rax; mov $19,%%rdi; mov $23,%%rsi; mov $29,%%r10; mov $31,%%r11; pxor %%xmm0,%%xmm0; pxor %%xmm1,%%xmm1" :::"rax","rdi","rsi","r10","r11","xmm0","xmm1","memory");
}
void release(uintptr_t address,void (*destroy)(uintptr_t))
{
 if(address && ((struct box *)address)->refs!=INT32_MAX) {
  unsigned i=index_of(address);if(!classes[i] || freed[i] || ((struct box *)address)->refs<=0) fail("release dead class");
  if(__atomic_sub_fetch(&((struct box *)address)->refs,1,__ATOMIC_SEQ_CST)==0) {
   if(!destroy) fail("missing class destructor");
   destroy(address);
  }
 }
 __asm__ volatile("mov $17,%%rax; mov $19,%%rdi; mov $23,%%rsi; mov $29,%%r10; mov $31,%%r11; pxor %%xmm0,%%xmm0; pxor %%xmm1,%%xmm1" :::"rax","rdi","rsi","r10","r11","xmm0","xmm1","memory");
}
#endif
/* C borrows inputs and returns an owned reference for each returned class field. */
struct holder CUse(struct holder p)
{
 if(p.first && !RefBox((uintptr_t)p.first,4,seed+41)) fail("C record argument hold");
 retain((uintptr_t)p.first);retain((uintptr_t)p.second);p.mark=!p.mark;return p;
}
struct wrap CWrap(struct wrap p)
{
 if(!p.tail || !RefBox((uintptr_t)p.holder.first,4,seed+42)) fail("C nested record hold");
 retain((uintptr_t)p.holder.first);retain((uintptr_t)p.holder.second);p.tail=false;return p;
}
struct floatonly CFloatOnly(struct floatonly p) { if(!RefFloat((uintptr_t)p.box,3,1.25)) fail("class fields must classify as pointers");retain((uintptr_t)p.box);return p; }
struct only COnly(struct only p) { if(!RefBox((uintptr_t)p.box,6,seed+41)) fail("C GP argument");retain((uintptr_t)p.box);return p; }
struct mix CMix(struct mix p) { if(!RefBox((uintptr_t)p.box,7,seed+41)) fail("C GP/SSE argument");retain((uintptr_t)p.box);p.scalar*=2;return p; }
struct reverse CReverse(struct reverse p) { if(!RefBox((uintptr_t)p.box,8,seed+41)) fail("C SSE/GP argument");retain((uintptr_t)p.box);p.scalar*=3;return p; }
static void check_scalar(struct holder p) { if(!RefBox((uintptr_t)p.first,9,seed+41)) fail("C scalar argument hold"); }
double CScalar(struct holder p) { check_scalar(p);return 1.25; }
bool CBool(struct holder p) { check_scalar(p);return true; }
int8_t CCode(struct holder p) { check_scalar(p);return -128; }
void CVoid(struct holder p) { check_scalar(p); }
uintptr_t DropFirst(uintptr_t address)
{
 struct holder *p=(void *)address;struct box *old=p->first;p->first=NULL;
 release((uintptr_t)old,NULL);return 1;
}
uint64_t CSnapshot(struct holder p,uint64_t changed)
{
 if(changed!=1 || !RefBox((uintptr_t)p.first,8,seed+41) || p.first!=p.second) fail("C argument snapshot");
 return p.first->value;
}
void End
(uintptr_t address) { end=address; }
uintptr_t allocate(uint64_t size) __asm__("mehfn.runtimeRawAlloc");
uintptr_t allocate(uint64_t size)
{
 if(!size) return (uintptr_t)(heap+cursor);
 if(allocated>=count || sizes[allocated]!=size) fail("allocation sequence");
 uintptr_t address=addresses[allocated++];cursor+=(unsigned)(size+15)&~15u;return address;
}
#if RECORD_CLASS_REFERENCE
uintptr_t class_allocate(uint64_t size) __asm__("mehfn.classAlloc");
uintptr_t class_allocate(uint64_t size)
{
 if(allocated>=count || !classes[allocated]) fail("class allocation sequence");
 uintptr_t address=allocate(size);((struct box *)address)->refs=1;return address;
}
#endif
void raw_free(uintptr_t address) __asm__("mehfn.runtimeRawFree");
void raw_free(uintptr_t address)
{
 unsigned i=index_of(address);if(freed[i]) fail("duplicate free");
 if(classes[i] && ((struct box *)address)->refs!=0) fail("free live class");
 freed[i]=true;frees++;memset((void *)address,0xdd,sizes[i]);
 __asm__ volatile("mov $17,%%rax; mov $19,%%rdi; mov $23,%%rsi; mov $29,%%r10; mov $31,%%r11; pxor %%xmm0,%%xmm0; pxor %%xmm1,%%xmm1" :::"rax","rdi","rsi","r10","r11","xmm0","xmm1","memory");
}
void nil_deref(uintptr_t file,int64_t line) __asm__("mehfn.nilDeref");
void nil_deref(uintptr_t file,int64_t line) { (void)file;(void)line;fail("nil dereference"); }
extern uint64_t Run(uint64_t,uint64_t) __asm__(VALUE_PREFIX "Run");
static void add(unsigned size,bool class_value)
{
 if(count>=128 || end+size>(uintptr_t)(heap+sizeof heap)) fail("test capacity");
 addresses[count]=end;sizes[count]=size;classes[count]=class_value;freed[count++]=false;end+=(size+15)&~15u;
}
static void holder(void) { add(24,false); }
static void made(void) { add(16,true);holder(); }
static void outer(void) { add(16,false);holder();made(); }
static void prepare(void)
{
 count=allocated=frees=0;end=(uintptr_t)(heap+cursor);
 switch(kind) {
 case 1: add(16,true);for(unsigned i=0;i<8;i++) holder();break;
 case 2: made();made();made();outer();outer();holder();break;
 case 3: made();holder();holder();made();holder();holder();holder();made();holder();made();holder();break;
 case 4:
  if(seed&1) made();else holder();holder();for(unsigned i=0;i<4;i++) made();
  add(16,false);holder();holder();made();holder();break;
 case 5:
  made();holder();holder();outer();add(16,false);holder();add(16,false);holder();
  for(unsigned i=0;i<3;i++) add(8,false);
  for(unsigned i=0;i<6;i++) add(16,false);
  for(unsigned i=0;i<8;i++) holder();
  break;
 case 6: for(unsigned i=0;i<4;i++) holder();add(16,false);for(unsigned i=0;i<3;i++) holder();break;
 case 7: add(8,false);add(16,true);add(16,true);add(8,false);break;
 case 8: add(16,true);for(unsigned i=0;i<3;i++) add(8,false);break;
 default: fail("invalid case");
 }
}
int main(void)
{
 for(seed=0;seed<32;seed++) for(kind=1;kind<=8;kind++) {
  prepare();uintptr_t expected=end;end=0;uint64_t result=Run(seed,kind);
  if(result || frees!=count || end!=expected) {
   fprintf(stderr,"record classes seed=%u case=%u result=%llu frees=%u/%u extent=%llu/%llu\n",seed,kind,(unsigned long long)result,frees,count,(unsigned long long)end,(unsigned long long)expected);return 1;
  }
  for(unsigned i=0;i<count;i++) if(!freed[i]) fail("leaked allocation");
  cursor=(unsigned)(end-(uintptr_t)heap);
 }
 puts("Record class fields: identity, reference counts, copies, owned projections, C ABIs and exact cleanup pass");return 0;
}

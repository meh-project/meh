#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#ifndef HEAP_NIL_CHECK
#define HEAP_NIL_CHECK 0
#endif
#ifndef HEAP_OVERRIDE
#define HEAP_OVERRIDE 0
#endif
#ifndef HEAP_HOST_DRIVER
#define HEAP_HOST_DRIVER 0
#endif
#if HEAP_HOST_DRIVER
#include <stdio.h>
#include <pthread.h>
_Alignas(16) unsigned char heap[65536] __asm__("__meh_heap_start");
__asm__(".globl __meh_heap_end\n.set __meh_heap_end, __meh_heap_start + 65536");
#endif
struct empty { int32_t refs; };
struct box {
 int32_t refs; bool flag; int64_t small; uint64_t middle; int64_t word;
 uint64_t wide; double single,rounded;
};
_Static_assert(sizeof(struct empty)==4,"empty layout");
_Static_assert(sizeof(struct box)==56,"box layout");
struct allocation { uintptr_t address; uint64_t size; bool freed; };
static struct allocation allocations[128];
static unsigned count,freed;
static bool failed;
static uintptr_t expected_frees[2];
static unsigned remaining_frees;
void Expect(uint64_t first,uint64_t second)
{
 if (remaining_frees) failed=true;
 expected_frees[0]=first; expected_frees[1]=second; remaining_frees=2;
}
void retain(uintptr_t address) __asm__("mehfn.retain");
void release(uintptr_t address,void (*deallocator)(uintptr_t)) __asm__("mehfn.release");
static unsigned find(uintptr_t address)
{
 for (unsigned i=0;i<count;i++) if (allocations[i].address==address) return i;
 if (count==128) __builtin_trap();
 allocations[count]=(struct allocation){address,0,false}; return count++;
}
uintptr_t allocate(uint64_t size) __asm__("mehfn.classAlloc");
#if HEAP_OVERRIDE
static _Alignas(16) unsigned char arena[8192];
static size_t cursor;
uintptr_t allocate(uint64_t size)
{
 if (size>64 || cursor+64>sizeof arena) __builtin_trap();
 uintptr_t address=(uintptr_t)(arena+cursor); cursor+=64;
 unsigned i=find(address); allocations[i].size=size;
 for (unsigned j=0;j<8;j++) ((uint64_t *)address)[j]=UINT64_C(0xa5a5a5a5a5a5a5a5);
 *(int32_t *)address=1; return address;
}
void retain(uintptr_t address)
{
 if (address && __atomic_load_n((int32_t *)address,__ATOMIC_SEQ_CST)!=INT32_MAX)
  __atomic_add_fetch((int32_t *)address,1,__ATOMIC_SEQ_CST);
}
void release(uintptr_t address,void (*deallocator)(uintptr_t))
{
 if (address && __atomic_load_n((int32_t *)address,__ATOMIC_SEQ_CST)!=INT32_MAX &&
  __atomic_sub_fetch((int32_t *)address,1,__ATOMIC_SEQ_CST)==0 && deallocator) deallocator(address);
}
#endif
void raw_free(uintptr_t address) __asm__("mehfn.runtimeRawFree");
static unsigned pending_deinit;
void EmptyDied(void) { pending_deinit++; }
void raw_free(uintptr_t address)
{
 unsigned i=find(address);
 int32_t refs=*(int32_t *)address;
 if (allocations[i].freed || (refs!=0 && refs!=INT32_MAX) ||
     (refs==INT32_MAX ? pending_deinit!=1 : pending_deinit!=0)) failed=true;
 if (refs==INT32_MAX) pending_deinit=0;
 if (remaining_frees) {
  if (address!=expected_frees[2-remaining_frees]) failed=true;
  remaining_frees--;
 }
 allocations[i].freed=true; freed++;
 // Caller results and staged owners must survive volatile register clobbers.
 __asm__ volatile("mov $17,%%rax; mov $19,%%rdi; mov $23,%%rsi; mov $29,%%r10; mov $31,%%r11; pxor %%xmm0,%%xmm0; pxor %%xmm1,%%xmm1"
  :::"rax","rdi","rsi","r10","r11","xmm0","xmm1","memory");
}
bool Verify(uint64_t address,int64_t kind,int64_t refs)
{
 if (!address || *(int32_t *)(uintptr_t)address!=refs) return false;
 unsigned i=find(address); if (allocations[i].freed) return false;
 if (HEAP_OVERRIDE && allocations[i].size!=(kind ? sizeof(struct box):sizeof(struct empty))) return false;
 if (!kind) return true;
 struct box *p=(struct box *)(uintptr_t)address;
 if (kind==3) return !p->flag && !p->small && !p->middle && !p->word && !p->wide && p->single==0.0 && p->rounded==0.0;
 return p->flag && p->small==-128 && p->middle==65535 && p->word==INT32_MIN &&
  p->wide==(kind==2 ? UINT64_C(1005):UINT64_C(18364758544493064720)) &&
  p->single==1.0000000000000002 && p->rounded==1.0;
}
bool Report(int64_t expected) { return !failed && !remaining_frees && freed==(uint64_t)expected; }
uint64_t Mutate(uint64_t address)
{
 struct box *p=(struct box *)(uintptr_t)address;
 if (p->refs!=2) failed=true;
 p->wide=1000; return 5;
}
#if !HEAP_NIL_CHECK
static void check_empty(struct empty *p,int32_t refs)
{
 if ((p ? p->refs:0)!=refs) failed=true;
}
struct empty *CView(struct empty *p) { return p; }
bool CBorrowCheck(struct empty *p,int64_t expected) { check_empty(p,(int32_t)expected); return true; }
double CFloat(struct empty *p,int64_t expected)
{
 check_empty(p,(int32_t)expected); return 1.0000000000000002;
}
int8_t CSmall(struct empty *p) { check_empty(p,1); return -128; }
bool CBool(struct empty *p) { check_empty(p,1); return true; }
void CZero(struct empty *p) { check_empty(p,1); }
struct empty *COwned(struct empty *p) { retain((uintptr_t)p); return p; }
struct empty *CNew(bool flag) { return flag ? (struct empty *)allocate(4):NULL; }
void CDispose(struct empty *a,struct empty *b)
{
 check_empty(a,1); check_empty(b,1); Expect((uintptr_t)a,(uintptr_t)b);
}
struct empty *CMany(struct empty *a,struct empty *b,struct empty *c,struct empty *d,struct empty *e,struct empty *f,struct empty *g,struct empty *h,struct empty *i)
{
 struct empty *args[]={a,b,c,d,e,f,g,h,i};
 for (unsigned n=0;n<9;n++) check_empty(args[n],1);
 retain((uintptr_t)a); return a;
}
int64_t Witness(uint64_t address,int64_t expected)
{
 check_empty((struct empty *)(uintptr_t)address,(int32_t)expected); return 17;
}
int64_t COrder(struct empty *p,int64_t witness)
{
 check_empty(p,2); if (witness!=17) failed=true; return 47;
}
#endif
#if HEAP_HOST_DRIVER
extern int64_t kernel(void) __asm__("mehfn.KernelMain");
#if !HEAP_NIL_CHECK
extern struct empty *view(struct empty *) __asm__("mehfn.View");
extern struct empty *implicit_view(struct empty *) __asm__("mehfn.ImplicitView");
extern struct empty *borrow_forward(struct empty *) __asm__("mehfn.BorrowForward");
extern struct empty *borrow_last(struct empty *,struct empty *,struct empty *,struct empty *,struct empty *,struct empty *,struct empty *,struct empty *,struct empty *) __asm__("mehfn.BorrowLast");
extern struct empty *take_pass(struct empty *) __asm__("mehfn.TakePass");
extern struct empty *make_empty(bool) __asm__("mehfn.Make");
extern struct empty *echo_empty(struct empty *) __asm__("mehfn.Echo");
extern void consume_empty(struct empty *) __asm__("mehfn.Consume");
extern struct empty *last(struct empty *,struct empty *,struct empty *,struct empty *,struct empty *,struct empty *,struct empty *,struct empty *,struct empty *) __asm__("mehfn.Last");
extern bool nine(struct empty *,struct empty *,struct empty *,struct empty *,struct empty *,struct empty *,struct empty *,struct empty *,struct empty *) __asm__("mehfn.Nine");
#endif
static int32_t concurrent_refs=1;
static unsigned callbacks;
static void callback(uintptr_t address)
{
 if (address!=(uintptr_t)&concurrent_refs || concurrent_refs) __builtin_trap();
 callbacks++;
}
static void *reference_worker(void *unused)
{
 (void)unused;
 for (unsigned i=0;i<10000;i++) {
  retain((uintptr_t)&concurrent_refs);
  release((uintptr_t)&concurrent_refs,callback);
 }
 return NULL;
}
int main(void)
{
 int64_t result=kernel();
 if (result || !Report(68)) {
  fprintf(stderr,"heap case=%lld allocations=%u frees=%u provider failure=%d\n",(long long)result,count,freed,failed);
  return result ? (int)result:99;
 }
#if !HEAP_NIL_CHECK
 struct empty *p=make_empty(true); if (!p || p->refs!=1) return 105;
 struct empty *q=echo_empty(p); if (q!=p || q->refs!=1) return 106;
 consume_empty(q); if (!Report(69)) return 107;
 p=make_empty(true); if (!p || p->refs!=1) return 108;
 for (unsigned i=0;i<8;i++) retain((uintptr_t)p);
 if (!nine(p,p,p,p,p,p,p,p,p) || !Report(70)) return 109;
 if (make_empty(false)) return 110;
 p=make_empty(true); if (!p || p->refs!=1) return 111;
 for (unsigned i=0;i<8;i++) retain((uintptr_t)p);
 q=last(p,p,p,p,p,p,p,p,p); if (q!=p || q->refs!=1) return 112;
 consume_empty(q); if (!Report(71)) return 113;
 p=make_empty(true); if (!p || p->refs!=1) return 114;
 if (view(p)!=p || implicit_view(p)!=p || borrow_forward(p)!=p || borrow_last(p,p,p,p,p,p,p,p,p)!=p || p->refs!=1) return 115;
 if (view(NULL) || borrow_forward(NULL) || borrow_last(NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL)) return 119;
 consume_empty(p); if (!Report(72)) return 116;
 p=make_empty(true); q=take_pass(p); if (q!=p || q->refs!=1) return 117;
 consume_empty(q); if (!Report(73)) return 118;


#endif
 pthread_t threads[4];
 for (unsigned i=0;i<4;i++) if (pthread_create(&threads[i],NULL,reference_worker,NULL)) return 100;
 for (unsigned i=0;i<4;i++) if (pthread_join(threads[i],NULL)) return 101;
 if (concurrent_refs!=1 || callbacks) return 102;
 release((uintptr_t)&concurrent_refs,callback);
 if (concurrent_refs || callbacks!=1) return 103;
 concurrent_refs=INT32_MAX;
 retain((uintptr_t)&concurrent_refs); release((uintptr_t)&concurrent_refs,callback);
 retain(0); release(0,callback);
 return concurrent_refs==INT32_MAX && callbacks==1 ? 0:104;
}
#endif
static bool witnessed;
uint64_t NilWitness(void) { witnessed=true; return 17; }
void nil_deref(uintptr_t file,int64_t line) __asm__("mehfn.nilDeref");
void nil_deref(uintptr_t file,int64_t line)
{
 if (HEAP_NIL_CHECK) {
  const char *name=(const char *)file; const char *base=name;
  for (;*name;name++) if (*name=='/') base=name+1;
  const char expected[]="nil.meh"; unsigned i=0;
  for (;expected[i] && base[i]==expected[i];i++) {}
  uint64_t result=(witnessed && line==7 && !expected[i] && !base[i]) ? 0:92;
  __asm__ volatile("syscall" :: "a"(231),"D"(result):"rcx","r11","memory");
 }
 __builtin_trap();
}

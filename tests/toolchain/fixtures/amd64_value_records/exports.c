#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
_Alignas(16) unsigned char heap[1048576] __asm__("__meh_heap_start");
__asm__(".globl __meh_heap_end\n.set __meh_heap_end, __meh_heap_start + 1048576");
static unsigned cursor,count,frees;
static uintptr_t addresses[4096];
static unsigned sizes[4096];
static bool freed[4096];
static void fail(const char *what) { fprintf(stderr,"record exports: %s\n",what);abort(); }
static void add(uintptr_t address,unsigned size)
{
 if(count==4096) fail("allocation count");
 addresses[count]=address;sizes[count]=size;freed[count++]=false;
 memset((void *)address,0xa5,size);
}
static void plan(unsigned size,unsigned repeat)
{
 while(repeat--) {
  if(cursor+size>sizeof heap) fail("heap extent");
  add((uintptr_t)(heap+cursor),size);cursor+=(size+15)&~15u;
 }
}
#ifdef RECORD_CLASS_HOSTED
static unsigned actual_cursor;
uintptr_t runtime_allocate(uint64_t size) __asm__("mehfn.runtimeRawAlloc");
uintptr_t runtime_allocate(uint64_t size)
{
 uintptr_t result=(uintptr_t)(heap+actual_cursor);
 if(!size) return result;
 unsigned i=0;while(i<count && addresses[i]!=result) i++;
 if(i==count || sizes[i]!=size) fail("hosted allocation plan");
 actual_cursor+=(unsigned)(size+15)&~15u;return result;
}
uintptr_t class_allocate(uint64_t size) __asm__("mehfn.classAlloc");
uintptr_t class_allocate(uint64_t size)
{ uintptr_t result=runtime_allocate(size);*(int32_t *)result=1;return result; }
void nil_deref(uintptr_t file,int64_t line) __asm__("mehfn.nilDeref");
void nil_deref(uintptr_t file,int64_t line) { (void)file;(void)line;fail("nil dereference"); }
#endif
static uintptr_t allocate(uint64_t size)
{
 static _Alignas(16) unsigned char external[8192];static unsigned used;
 if(size!=16 || used+size>sizeof external) fail("C class allocation");
 uintptr_t result=(uintptr_t)(external+used);used+=(unsigned)size;add(result,(unsigned)size);return result;
}
void deallocate(uintptr_t address) __asm__("mehfn.runtimeRawFree");
void deallocate(uintptr_t address)
{
 if(!address) return;
 unsigned i=0;while(i<count && addresses[i]!=address) i++;
 if(i==count || freed[i]) fail("invalid/double free");
 freed[i]=true;frees++;memset((void *)address,0xdd,sizes[i]);
 __asm__ volatile("pxor %%xmm0,%%xmm0; pxor %%xmm1,%%xmm1" :::"xmm0","xmm1","memory");
}
#ifdef RECORD_CLASS_OVERRIDE
void retain(uintptr_t address) __asm__("mehfn.retain");
void retain(uintptr_t address)
{
 if(address && *(int32_t *)address!=INT32_MAX) {
  if(*(int32_t *)address<=0) fail("retain dead class");
  __atomic_add_fetch((int32_t *)address,1,__ATOMIC_SEQ_CST);
 }
 __asm__ volatile("mov $17,%%rax; mov $19,%%rdi; mov $23,%%rsi; mov $29,%%r10; mov $31,%%r11; pxor %%xmm0,%%xmm0; pxor %%xmm1,%%xmm1" :::"rax","rdi","rsi","r10","r11","xmm0","xmm1","memory");
}
void release(uintptr_t address,void (*destroy)(uintptr_t)) __asm__("mehfn.release");
void release(uintptr_t address,void (*destroy)(uintptr_t))
{
 if(address && *(int32_t *)address!=INT32_MAX) {
  if(*(int32_t *)address<=0 || !destroy) fail("release dead class");
  if(__atomic_sub_fetch((int32_t *)address,1,__ATOMIC_SEQ_CST)==0) destroy(address);
 }
 __asm__ volatile("mov $17,%%rax; mov $19,%%rdi; mov $23,%%rsi; mov $29,%%r10; mov $31,%%r11; pxor %%xmm0,%%xmm0; pxor %%xmm1,%%xmm1" :::"rax","rdi","rsi","r10","r11","xmm0","xmm1","memory");
}
#endif
extern uintptr_t Cursor(void) __asm__("exports.Cursor");
static void balanced(void)
{
 if(Cursor()!=(uintptr_t)(heap+cursor)) fail("allocation extent");
 if(count!=frees) fail("leaked wrapper or argument");
}
struct tiny { bool a,b,c; };
struct flags { bool values[17]; };
extern struct flags FlagsEcho(struct flags) __asm__("exports.FlagsEcho");
struct pair { uint64_t first,second; };
struct mixed { int64_t number; double fraction; };
struct reverse { double fraction; uint64_t number; };
struct doubles { double first,second; };
struct big { uint64_t first,second,third; };
struct nested { struct pair pair; struct tiny flags; struct mixed mixed; };
struct box { int32_t refs; uint64_t value; };
struct owned { struct box *box; uint64_t tag; };
struct deep { struct owned item; struct box *again; };
#define API(result,name,args) extern result name args __asm__("exports." #name)
API(struct tiny,TinyEcho,(struct tiny));
API(struct pair,PairEcho,(struct pair));
API(struct mixed,MixedEcho,(struct mixed));
API(struct reverse,ReverseEcho,(struct reverse));
API(struct doubles,DoublesEcho,(struct doubles));
API(struct big,BigEcho,(struct big));
API(struct nested,NestedEcho,(struct nested));
API(struct pair,GPOverflow,(uint64_t,uint64_t,uint64_t,uint64_t,uint64_t,struct pair,uint64_t));
API(struct doubles,FPOverflow,(double,double,double,double,double,double,double,double,double,struct doubles,uint64_t));
API(int8_t,Signed,(struct pair));
API(double,Fraction,(struct pair));
API(bool,Boolean,(struct pair));
API(void,Void,(struct pair));
API(uint64_t,Borrow,(struct pair));
API(struct pair,BorrowResult,(struct pair));
API(uint64_t,Consume,(struct owned));
API(uint64_t,BorrowOwned,(struct owned));
API(struct owned,OwnedEcho,(struct owned));
API(struct owned,BorrowOwnedResult,(struct owned));
API(struct owned,Make,(uint64_t));
API(uint64_t,Private,(uint64_t));
API(struct deep,DeepEcho,(struct deep));
API(struct deep,DeepBorrow,(struct deep));
API(struct nested,Zero,(void));
API(int8_t,Narrow,(struct pair,int8_t,bool));
struct words { uint64_t value; bool flag; };
struct records { struct pair pair; struct tiny tiny; };
struct owned_many { struct owned owned; struct box *box; bool flag; };
struct borrow_many { struct owned owned; struct box *box; };
struct from_box { struct box *box; struct owned owned; };
API(struct words,Words,(uint64_t));
API(struct mixed,MixedPair,(void));
API(struct doubles,FloatPair,(void));
API(struct doubles,Converted,(void));
API(struct tiny,BoolPack,(void));
API(struct flags,Bool17,(void));
API(struct records,Records,(uint64_t));
API(struct owned_many,OwnedMany,(uint64_t));
API(struct borrow_many,BorrowMany,(struct owned,struct box *));
API(struct from_box,FromBox,(struct box *));
API(struct records,ManyArgs,(uint64_t,uint64_t,uint64_t,uint64_t,uint64_t,uint64_t,uint64_t,struct pair,double,double,double,double,double,double,double,double,double,uint64_t));
static struct owned input(uint64_t seed)
{
 struct box *b=(void *)allocate(sizeof *b);b->refs=1;b->value=seed;
 return (struct owned){b,seed+1};
}
int main(void)
{
 for(unsigned seed=0;seed<32;seed++) {
  struct { struct flags value; unsigned char canary[16]; } guarded;
  memset(&guarded,0x5a,sizeof guarded);
  struct flags flags={{false}};flags.values[0]=true;
  plan(17,2);
  guarded.value=FlagsEcho(flags);
  if(!guarded.value.values[0] || !guarded.value.values[16] || guarded.value.values[1]) fail("byte aggregate");
  for(unsigned i=0;i<sizeof guarded.canary;i++) if(guarded.canary[i]!=0x5a) fail("sret overwrite");
  balanced();
  plan(3,2);
  struct tiny t=TinyEcho((struct tiny){seed&1,seed&2,seed&4});
  if(t.a==!!(seed&1) || t.b!=!!(seed&2) || t.c==!!(seed&4)) fail("tiny registers");
  balanced();
  plan(16,2);
  struct pair p=PairEcho((struct pair){seed,seed+1});
  if(p.first!=seed+2 || p.second!=seed+4) fail("GP result");
  balanced();
  plan(16,2);
  struct mixed m=MixedEcho((struct mixed){-2,1.25});
  if(m.number!=-1 || m.fraction!=2.5) fail("mixed result");
  balanced();
  plan(16,2);
  struct reverse r=ReverseEcho((struct reverse){1.25,seed});
  if(r.fraction!=2.5 || r.number!=seed+7) fail("reverse result");
  balanced();
  plan(16,2);
  struct doubles d=DoublesEcho((struct doubles){1.25,2.5});
  if(d.first!=2.5 || d.second!=7.5) fail("SSE result");
  balanced();
  plan(24,2);
  struct big b=BigEcho((struct big){seed,seed+1,seed+2});
  if(b.first!=seed+3 || b.second!=seed+6 || b.third!=seed+9) fail("memory result");
  balanced();
  for(unsigned copy=0;copy<2;copy++) { plan(24,1);plan(16,1);plan(3,1);plan(16,1); }
  struct nested n=NestedEcho((struct nested){{seed,seed+1},{true,false,true},{-128,1.25}});
  if(n.pair.first!=seed+2 || n.pair.second!=seed+1 || !n.flags.a || !n.flags.b || !n.flags.c || n.mixed.number!=-128 || n.mixed.fraction!=2.5) fail("nested layouts");
  balanced();
  plan(16,2);
  p=GPOverflow(1,2,3,4,5,(struct pair){seed,seed+1},6);
  if(p.first!=seed+21 || p.second!=seed+1) fail("GP exhaustion");
  balanced();
  plan(16,2);
  d=FPOverflow(1,2,3,4,5,6,7,8,9,(struct doubles){1.25,2.5},7);
  if(d.first!=53.25 || d.second!=2.5) fail("SSE exhaustion");
  balanced();
  plan(16,4);
  if(Signed(p)!=-128 || Fraction(p)!=1.25 || !Boolean(p) || Boolean((struct pair){0,0})) fail("scalar C results");
  balanced();
  plan(16,1);Void(p);
  balanced();
  plan(16,1);
  if(Borrow(p)!=p.first+9) fail("borrowed copy");
  balanced();
  plan(16,1);
  struct pair q=BorrowResult(p);if(q.first!=p.first || q.second!=p.second) fail("borrowed result");
  balanced();
  plan(16,1);
  if(Consume(input(seed))!=2*seed+1) fail("owned input");
  balanced();
  plan(16,1);
  struct owned o=input(seed);if(BorrowOwned(o)!=2*seed+1 || o.box->refs!=1) fail("borrowed input retain");
  deallocate((uintptr_t)o.box);
  balanced();
  plan(16,2);o=OwnedEcho(input(seed));if(o.box->value!=seed || o.box->refs!=1 || o.tag!=seed+8) fail("owned result transfer");
  deallocate((uintptr_t)o.box);
  balanced();
  plan(16,1);o=input(seed);struct owned view=BorrowOwnedResult(o);
  if(view.box!=o.box || view.tag!=o.tag || o.box->refs!=1) fail("borrowed result lifetime");
  deallocate((uintptr_t)o.box);
  balanced();
  plan(16,2);o=Make(seed);if(o.box->value!=seed || o.box->refs!=1 || o.tag!=seed+1) fail("fresh owned result");
  deallocate((uintptr_t)o.box);
  balanced();
  plan(16,2);plan(24,2);
  if(Private(seed)!=3*seed+15) fail("private call ABI");
  balanced();
  for(unsigned borrowed=0;borrowed<2;borrowed++) {
   plan(16,1);plan(16,1);
   if(!borrowed) { plan(16,1);plan(16,1); }
   o=input(seed);o.box->refs=2;
   struct deep deep={o,o.box};
   struct deep copy=borrowed?DeepBorrow(deep):DeepEcho(deep);
   if(copy.item.box!=o.box || copy.again!=o.box || o.box->refs!=2 || copy.item.tag!=seed+(borrowed?1:4)) fail("nested class ownership");
   deallocate((uintptr_t)o.box);balanced();
  }
  struct nested zero=Zero();
  if(zero.pair.first || zero.pair.second || zero.flags.a || zero.flags.b || zero.flags.c || zero.mixed.number || zero.mixed.fraction) fail("null record projection");
  balanced();
  plan(16,1);
  if(Narrow(p,-128,(seed&1)!=0)!=((seed&1)?-128:-127)) fail("narrow C arguments");
  balanced();
  struct words words=Words(seed);
  if(words.value!=(uint8_t)(seed+255) || words.flag!=!!(seed&1)) fail("tuple integer/bool result");
  m=MixedPair();if(m.number!=-128 || m.fraction!=1.0000000000000002) fail("tuple mixed result");
  d=FloatPair();if(d.first!=1.25 || d.second!=1.0000000000000002) fail("tuple SSE result");
  d=Converted();if(d.first!=18446744073709551616.0 || d.second != -128.0) fail("forwarded result coercions");
  t=BoolPack();if(!t.a || t.b || !t.c) fail("packed boolean tuple");
  memset(&guarded,0x5a,sizeof guarded);guarded.value=Bool17();
  for(unsigned i=0;i<17;i++) if(guarded.value.values[i]!=(i%2==0)) fail("17-byte boolean tuple");
  for(unsigned i=0;i<sizeof guarded.canary;i++) if(guarded.canary[i]!=0x5a) fail("tuple sret overwrite");
  balanced();
  plan(16,1);plan(3,1);struct records records=Records(seed);
  if(records.pair.first!=seed || records.pair.second!=seed+1 || !records.tiny.a || records.tiny.b || !records.tiny.c) fail("inline record tuple");
  balanced();
  plan(16,1);plan(16,1);plan(3,1);
  records=ManyArgs(1,2,3,4,5,6,7,(struct pair){seed,seed+1},1,2,3,4,5,6,7,8,9,8);
  if(records.pair.first!=seed+36 || records.pair.second!=seed+46 || !records.tiny.a || records.tiny.b || !records.tiny.c) fail("tuple GP/SSE/stack arguments");
  balanced();
  plan(16,3);struct owned_many owners=OwnedMany(seed);
  if(owners.owned.box!=owners.box || owners.box->refs!=2 || owners.box->value!=seed || owners.owned.tag!=seed+1 || !owners.flag) fail("owned tuple transfer");
  owners.box->refs-=2;deallocate((uintptr_t)owners.box);balanced();
  plan(16,1);o=input(seed);struct borrow_many loan=BorrowMany(o,o.box);
  if(loan.owned.box!=o.box || loan.box!=o.box || loan.owned.tag!=o.tag || o.box->refs!=1) fail("borrowed C tuple");
  deallocate((uintptr_t)o.box);balanced();
  plan(16,1);o=input(seed);struct from_box from=FromBox(o.box);
  if(from.box!=o.box || from.owned.box!=o.box || from.owned.tag!=1 || o.box->refs!=2) fail("mixed tuple ownership");
  o.box->refs-=2;deallocate((uintptr_t)o.box);balanced();


 }
 return 0;
}

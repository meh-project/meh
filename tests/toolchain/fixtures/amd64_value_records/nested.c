#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#ifndef VALUE_PREFIX
#define VALUE_PREFIX "nested."
#endif
_Alignas(16) unsigned char heap[1048576] __asm__("__meh_heap_start");
__asm__(".globl __meh_heap_end\n.set __meh_heap_end, __meh_heap_start + 1048576");
struct leaf { bool flag; int64_t small; double value; };
struct pair { struct leaf left,right; bool mark; };
struct parent { bool head; struct pair pair; bool tail; };
struct bits { bool a,b,c; };
struct flags { bool head; struct bits bits; bool tail; };
struct word { uint64_t value; };
struct envelope { struct word child; };
struct floats { double first,second; };
struct hfa { struct floats child; };
struct private_pair { struct leaf *left,*right; bool mark; };
_Static_assert(sizeof(struct leaf)==24 && sizeof(struct private_pair)==24,"private storage");
_Static_assert(sizeof(struct pair)==56 && sizeof(struct parent)==72 && sizeof(struct flags)==5,"C storage");
static unsigned cursor,count,allocated,frees,seed,kind;
static uintptr_t addresses[128],end;
static unsigned sizes[128];
static bool freed[128];
static void fail(const char *message) { fprintf(stderr,"nested seed=%u case=%u: %s\n",seed,kind,message);abort(); }
static unsigned index_of(uintptr_t address)
{
 for(unsigned i=0;i<count;i++) if(addresses[i]==address) return i;
 fail("address is not an allocation start");return 0;
}
static void live(uintptr_t address) { if(freed[index_of(address)]) fail("read freed storage"); }
bool Check(uintptr_t address,int64_t small,bool mark)
{
 live(address);const struct private_pair *p=(void *)address;live((uintptr_t)p->left);live((uintptr_t)p->right);
 return p->left!=p->right && p->left->small==small && p->mark==mark && p->left->flag==mark && p->left->value==(mark ? 1.0000000000000002 : 0.0) && !p->right->flag && p->right->value==0.0;
}
bool Independent(uintptr_t first,uintptr_t second)
{
 live(first);live(second);const struct private_pair *a=(void *)first,*b=(void *)second;
 live((uintptr_t)a->left);live((uintptr_t)a->right);live((uintptr_t)b->left);live((uintptr_t)b->right);
 return a!=b && a->left!=b->left && a->left!=b->right && a->right!=b->left && a->right!=b->right;
}
bool EmptyLeft(uintptr_t address) { live(address);return ((struct private_pair *)address)->left==NULL; }
struct pair CPair(struct pair p)
{
 if(p.left.flag!=(kind==7) || p.left.value!=(kind==7 ? 1.0000000000000002 : 0.0) || p.right.flag || p.right.value!=0.0 || !p.mark) fail("C nested scalar fields");
 p.left.small++;p.right.small++;return p;
}
struct parent CParent(struct parent p) { p.pair.left.small+=2;return p; }
struct flags CFlags(struct flags p) { p.head=!p.head;p.tail=!p.tail;p.bits.a=!p.bits.a;p.bits.b=!p.bits.b;return p; }
struct envelope CEnvelope(struct envelope p) { p.child.value+=7;return p; }
struct hfa CHFA(struct hfa p) { p.child.first*=2;p.child.second*=3;return p; }
void End(uintptr_t address) { end=address; }
uintptr_t allocate(uint64_t size) __asm__("mehfn.runtimeRawAlloc");
uintptr_t allocate(uint64_t size)
{
 if(!size) return (uintptr_t)(heap+cursor);
 if(allocated>=count || size!=sizes[allocated]) fail("allocation sequence");
 uintptr_t address=addresses[allocated++];cursor+=(unsigned)(size+15)&~15u;return address;
}
void raw_free(uintptr_t address) __asm__("mehfn.runtimeRawFree");
void raw_free(uintptr_t address)
{
 unsigned i=index_of(address);if(freed[i]) fail("duplicate free");freed[i]=true;frees++;
 memset((void *)address,0xdd,sizes[i]);
}
void nil_deref(uintptr_t file,int64_t line) __asm__("mehfn.nilDeref");
void nil_deref(uintptr_t file,int64_t line) { (void)file;(void)line;fail("nil dereference"); }
extern uint64_t Run(uint64_t,uint64_t) __asm__(VALUE_PREFIX "Run");
static void append(unsigned size)
{
 if(count>=128 || end+size>(uintptr_t)(heap+sizeof heap)) fail("test capacity");
 addresses[count]=end;sizes[count]=size;freed[count++]=false;end+=(size+15)&~15u;
}
static void prepare(void)
{
 count=allocated=frees=0;end=(uintptr_t)(heap+cursor);
 static const unsigned blocks[]={0,14,38,48,19,32,43,28,12};
 unsigned n=blocks[kind];if(kind==6 && (seed&1)) n+=2;
 for(unsigned i=0;i<n;i++) append(24);
 if(kind==7) {
  static const unsigned extra[]={24,3,3,24,3,24,3,8,8,8,8,8,8,8,8,16,16,8,16,8,16};
  for(unsigned i=0;i<sizeof extra/sizeof *extra;i++) append(extra[i]);
 }
}
int main(void)
{
 for(seed=0;seed<32;seed++) for(kind=1;kind<=8;kind++) {
  prepare();uintptr_t expected_end=end;end=0;
  uint64_t result=Run(seed,kind);
  if(result || frees!=count || end!=expected_end) {
   fprintf(stderr,"nested seed=%u case=%u result=%llu frees=%u/%u extent=%llu/%llu\n",seed,kind,(unsigned long long)result,frees,count,(unsigned long long)end,(unsigned long long)expected_end);return 1;
  }
  for(unsigned i=0;i<count;i++) if(!freed[i]) fail("leaked allocation");
  cursor=(unsigned)(end-(uintptr_t)heap);
 }
 puts("Nested records: private/C layouts, deep copies, calls, projections, moves, comparisons and exact cleanup pass");return 0;
}

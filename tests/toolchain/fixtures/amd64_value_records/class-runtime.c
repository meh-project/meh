#include <stdbool.h>
#include <stdint.h>
#include <stddef.h>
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
static unsigned seed,kind,cursor,count,allocated,frees;
static uintptr_t addresses[128],end;
static unsigned sizes[128];
static bool classes[128],freed[128];
#ifdef RECORD_CLASS_HOSTED
static uintptr_t weak_slots[128];
#endif
static void fail(const char *message) { fprintf(stderr,"record classes seed=%u case=%u: %s\n",seed,kind,message);abort(); }
static unsigned index_of(uintptr_t address)
{
 for(unsigned i=0;i<count;i++) if(addresses[i]==address) return i;
 fail("address is not an allocation start");return 0;
}
static unsigned case_count(void);
static void prepare(void);
static void before_free(unsigned index);
#if RECORD_CLASS_REFERENCE || RECORD_CLASS_OVERRIDE
static void before_destroy(unsigned index);
#endif
void retain(uintptr_t address) __asm__("mehfn.retain");
void release(uintptr_t address,void (*destroy)(uintptr_t)) __asm__("mehfn.release");
#if RECORD_CLASS_REFERENCE || RECORD_CLASS_OVERRIDE
void retain(uintptr_t address)
{
 if(address && (*(int32_t *)address)!=INT32_MAX) {
  unsigned i=index_of(address);if(!classes[i] || freed[i] || (*(int32_t *)address)<=0) fail("retain dead class");
  __atomic_add_fetch(&(*(int32_t *)address),1,__ATOMIC_SEQ_CST);
 }
 __asm__ volatile("mov $17,%%rax; mov $19,%%rdi; mov $23,%%rsi; mov $29,%%r10; mov $31,%%r11; pxor %%xmm0,%%xmm0; pxor %%xmm1,%%xmm1" :::"rax","rdi","rsi","r10","r11","xmm0","xmm1","memory");
}
void release(uintptr_t address,void (*destroy)(uintptr_t))
{
 if(address && (*(int32_t *)address)!=INT32_MAX) {
  unsigned i=index_of(address);if(!classes[i] || freed[i] || (*(int32_t *)address)<=0) fail("release dead class");
  if(__atomic_sub_fetch(&(*(int32_t *)address),1,__ATOMIC_SEQ_CST)==0) {
   if(!destroy) fail("missing class destructor");
   before_destroy(i);destroy(address);
  }
 }
 __asm__ volatile("mov $17,%%rax; mov $19,%%rdi; mov $23,%%rsi; mov $29,%%r10; mov $31,%%r11; pxor %%xmm0,%%xmm0; pxor %%xmm1,%%xmm1" :::"rax","rdi","rsi","r10","r11","xmm0","xmm1","memory");
}
#endif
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
 uintptr_t address=allocate(size);(*(int32_t *)address)=1;
#ifdef RECORD_CLASS_HOSTED
 weak_slots[index_of(address)]=address;
#endif
 return address;
}
#endif
void raw_free(uintptr_t address) __asm__("mehfn.runtimeRawFree");
void raw_free(uintptr_t address)
{
 unsigned i=index_of(address);if(freed[i]) fail("duplicate free");
#ifdef RECORD_CLASS_HOSTED
 if(weak_slots[i]) fail("free with live weak reference");
#endif
 if(classes[i] && (*(int32_t *)address)!=0) fail("free live class");
 before_free(i);freed[i]=true;frees++;memset((void *)address,0xdd,sizes[i]);
 __asm__ volatile("mov $17,%%rax; mov $19,%%rdi; mov $23,%%rsi; mov $29,%%r10; mov $31,%%r11; pxor %%xmm0,%%xmm0; pxor %%xmm1,%%xmm1" :::"rax","rdi","rsi","r10","r11","xmm0","xmm1","memory");
}
#ifdef RECORD_CLASS_HOSTED
void weak_nil(uintptr_t address) __asm__("mehfn.weakNil");
void weak_nil(uintptr_t address)
{
 unsigned i=index_of(address);if(freed[i]) fail("clear weak reference after free");
 if(classes[i] && (*(int32_t *)address!=0 || weak_slots[i]!=address)) fail("clear live/cleared class weak reference");
 weak_slots[i]=0;
 __asm__ volatile("mov $17,%%rax; mov $19,%%rdi; mov $23,%%rsi; mov $29,%%r10; mov $31,%%r11; pxor %%xmm0,%%xmm0; pxor %%xmm1,%%xmm1" :::"rax","rdi","rsi","r10","r11","xmm0","xmm1","memory");
}
#endif
void nil_deref(uintptr_t file,int64_t line) __asm__("mehfn.nilDeref");
void nil_deref(uintptr_t file,int64_t line) { (void)file;(void)line;fail("nil dereference"); }
extern uint64_t Run(uint64_t,uint64_t) __asm__(VALUE_PREFIX "Run");
static void add(unsigned size,bool class_value)
{
 if(count>=128 || end+size>(uintptr_t)(heap+sizeof heap)) fail("test capacity");
 addresses[count]=end;sizes[count]=size;classes[count]=class_value;freed[count++]=false;end+=(size+15)&~15u;
}
int main(void)
{
 for(seed=0;seed<32;seed++) for(kind=1;kind<=case_count();kind++) {
  prepare();uintptr_t expected=end;end=0;memset(heap+cursor,0xa5,sizeof heap-cursor);uint64_t result=Run(seed,kind);
  if(result || frees!=count || end!=expected) {
   fprintf(stderr,"record classes seed=%u case=%u result=%llu frees=%u/%u extent=%llu/%llu\n",seed,kind,(unsigned long long)result,frees,count,(unsigned long long)end,(unsigned long long)expected);return 1;
  }
  for(unsigned i=0;i<count;i++) if(!freed[i]) fail("leaked allocation");
  cursor=(unsigned)(end-(uintptr_t)heap);
 }
 puts("Class/value ownership, layouts, C calls and exact cleanup pass");return 0;
}

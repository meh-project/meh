#include <stdbool.h>
#include <stdint.h>
#include <stdlib.h>
struct box { int32_t refs; int64_t value; };
static int64_t frees;
static uintptr_t last_free;
static _Alignas(16) unsigned char arena[4096];
static uint64_t cursor;
static unsigned raw_count;
uintptr_t raw_allocate(uint64_t size) __asm__("mehfn.runtimeRawAlloc");
uintptr_t raw_allocate(uint64_t size)
{
 if (size!=16 || cursor+size>sizeof arena) { abort(); }
 uintptr_t result=(uintptr_t)(arena+cursor); cursor+=size; raw_count++; return result;
}
int64_t Frees(void) { return frees; }
uint64_t LastFree(void) { return last_free; }
uintptr_t allocate(uint64_t size) __asm__("mehfn.classAlloc");
uintptr_t allocate(uint64_t size)
{
 if (size!=sizeof(struct box)) abort();
 struct box *p=(struct box *)raw_allocate(size); p->refs=1; return (uintptr_t)p;
}
void retain(uintptr_t address) __asm__("mehfn.retain");
void retain(uintptr_t address) { if (address) ++((struct box *)address)->refs; }
void release(uintptr_t address,void (*destroy)(uintptr_t)) __asm__("mehfn.release");
void release(uintptr_t address,void (*destroy)(uintptr_t))
{
 if (address && --((struct box *)address)->refs==0) destroy(address);
}
void raw_free(uintptr_t address) __asm__("mehfn.runtimeRawFree");
void raw_free(uintptr_t address)
{
 if (!address || ((struct box *)address)->refs) { abort(); }
 frees++; last_free=address;
}
void nil_deref(uintptr_t file,int64_t line) __asm__("mehfn.nilDeref");
void nil_deref(uintptr_t file,int64_t line) { (void)file; (void)line; abort(); }
void div_zero(uintptr_t file,int64_t line) __asm__("mehfn.divZero");
void div_zero(uintptr_t file,int64_t line) { (void)file; (void)line; abort(); }
extern int64_t programme(void) __asm__("mehfn.KernelMain");
int main(void)
{
 return programme()!=7 || frees!=2 || raw_count!=4 || cursor!=64;
}

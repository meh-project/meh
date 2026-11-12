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

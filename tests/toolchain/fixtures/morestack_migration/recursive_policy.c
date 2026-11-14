#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifndef PREFIX
#define PREFIX "recursion."
#endif
extern int64_t Recur(int64_t, int64_t, int64_t, int64_t, int64_t, int64_t,
                     int64_t, int64_t, double, double, double) __asm__(PREFIX "Recur");
extern uint64_t BitRecur(int64_t, uint64_t) __asm__(PREFIX "BitRecur");
extern int64_t MutualA(int64_t) __asm__(PREFIX "MutualA");
extern uint64_t run_moving(uint64_t, uint64_t, uint64_t);
uintptr_t moving_top, host_sp, moving_depth, moving_bait, moving_mode;
static unsigned char emergency[262144] __attribute__((aligned(16)));
static unsigned char *active;
static size_t capacity;
static uintptr_t limit;
static unsigned migrations, queries;

static void fail(const char *message) {
	fprintf(stderr, "recursive stack: %s\n", message);
	abort();
}
uintptr_t meh_stack_limit(void) {
	++queries;
	// Deliberately destroy argument registers. Generated parameter homes must
	// already contain every GP, FP and incoming-stack argument.
	__asm__ volatile("xor %%edi,%%edi; xor %%esi,%%esi; xor %%edx,%%edx; xor %%ecx,%%ecx;"
	                 "xor %%r8d,%%r8d; xor %%r9d,%%r9d; xor %%r10d,%%r10d; xor %%r11d,%%r11d;"
	                 "pxor %%xmm0,%%xmm0; pxor %%xmm1,%%xmm1; pxor %%xmm2,%%xmm2;"
	                 "pxor %%xmm3,%%xmm3; pxor %%xmm4,%%xmm4; pxor %%xmm5,%%xmm5;"
	                 "pxor %%xmm6,%%xmm6; pxor %%xmm7,%%xmm7;"
	                 : : : "rdi","rsi","rdx","rcx","r8","r9","r10","r11",
	                 "xmm0","xmm1","xmm2","xmm3","xmm4","xmm5","xmm6","xmm7","cc");
	return limit;
}
uintptr_t meh_tls_stack_limit_get(void) { return limit; }
void meh_tls_stack_limit_set(uintptr_t value) { limit = value; }
uintptr_t meh_tls_alt_stack_get(void) { return (uintptr_t)emergency; }
uintptr_t policy(uint64_t, uintptr_t, uintptr_t) __asm__("mehfn.coroMorestack");
uintptr_t policy(uint64_t reserve, uintptr_t entry, uintptr_t old_limit) {
	if (limit || !old_limit || reserve < 768 || reserve > 4096 ||
	    entry < (uintptr_t)active || entry >= moving_top || (entry & 15))
		fail("migration entry/limit/reserve ABI");
	size_t bytes = moving_top - entry, next_capacity = capacity;
	while (next_capacity < bytes + 8192)
		next_capacity *= 2;
	unsigned char *next = malloc(next_capacity);
	if (!next) fail("allocation");
	uintptr_t next_top = (uintptr_t)next + next_capacity;
	uintptr_t moved = next_top - bytes;
	memcpy((void *)moved, (void *)entry, bytes);
	intptr_t delta = moved - entry;
	uintptr_t fp = *(uintptr_t *)entry;
	*(uintptr_t *)moved = fp ? fp + delta : 0;
	unsigned frames = 0;
	while (fp) {
		if (fp < entry || fp + 16 > moving_top || (fp & 15) || ++frames > 2048)
			fail("frame chain");
		uintptr_t parent = *(uintptr_t *)fp;
		*(uintptr_t *)(fp + delta) = parent ? parent + delta : 0;
		fp = parent;
	}
	free(active);
	active = next; capacity = next_capacity; moving_top = next_top;
	limit = moved - 2048;
	if (++migrations > 128) fail("excessive migrations");
	return moved;
}
static int64_t expected(int64_t n) { return 34 + 34*n + n*(n+1)/2; }
int main(void) {
	const int64_t depths[] = {0,1,3,40,160};
	for (unsigned i = 0; i < sizeof depths / sizeof depths[0]; ++i) {
		int64_t n = depths[i];
		int64_t value = Recur(n,1,2,3,4,5,6,7,1,2,3), mutual = MutualA(n);
		uint64_t bits = BitRecur(n,UINT64_C(0x8123456789abcdef));
		if (value != expected(n) || mutual != n + 7 || bits != UINT64_C(0x8123456789abcdef)) {
			fprintf(stderr, "depth=%lld mixed=%lld expected=%lld mutual=%lld bits=%llx\n",
			        (long long)n, (long long)value, (long long)expected(n), (long long)mutual, (unsigned long long)bits);
			fail("ordinary GP/FP/stack recursion");
		}
	}
#ifndef LLVM_CONTROL
	if (!queries) fail("missing stack checks");
	for (unsigned mode = 0; mode < 2; ++mode) {
		capacity = 65536; active = malloc(capacity);
		if (!active) fail("initial stack allocation");
		moving_top = (uintptr_t)active + capacity;
		uintptr_t bait = moving_top - 128;
		// The second case enters below the logical limit, exercising the
		// unsigned subtraction's borrow path before any user body executes.
		limit = moving_top - (mode ? 16 : 2048); migrations = 0;
		uint64_t result = run_moving(160,bait,mode);
		if (result != (mode ? bait : (uint64_t)expected(160)) || migrations < 2)
			fail("moved frames/arguments or numeric address lookalike");
		free(active); active = NULL; limit = 0;
	}
	puts("native recursive stack: direct/mutual calls, GP/FP/stack arguments and repeated migration pass");
#else
	puts("LLVM recursive semantics: GP/FP/stack arguments and direct/mutual calls pass");
#endif
	return 0;
}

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
#ifdef FRAME_ROOTS_CONTROL
#include <sys/wait.h>
#include <unistd.h>
struct root_cell { int32_t refs; int64_t value; uint64_t bits; };
_Static_assert(sizeof(struct root_cell) == 24, "root cell runtime layout");
extern uint64_t Borrowed(int64_t, struct root_cell *, uint64_t) __asm__(PREFIX "Borrowed");
extern uint64_t BorrowedStack(int64_t,int64_t,int64_t,int64_t,int64_t,int64_t,
                             struct root_cell *,int64_t,uint64_t) __asm__(PREFIX "BorrowedStack");
extern double BorrowedFloat(int64_t,struct root_cell *,double,double) __asm__(PREFIX "BorrowedFloat");
#ifndef LLVM_CONTROL
static uint64_t coro[(CORO_SIZE+7)/8], exec[(EXEC_SIZE+7)/8];
#endif
static uintptr_t current_coro;
uintptr_t moving_cell;
uintptr_t meh_stack_limit(void);
uintptr_t meh_tls_coro_get(void) { (void)meh_stack_limit(); return current_coro; }
extern void RootRelocate(uint64_t,uint64_t,int64_t) __asm__("rootabi.RootRelocate");
void root_nil(uint64_t file, int64_t line) __asm__("mehfn.nilDeref");
void root_nil(uint64_t file, int64_t line) { (void)file; (void)line; _Exit(74); }
#endif
static unsigned char emergency[262144] __attribute__((aligned(16)));
static unsigned char *active;
static size_t capacity;
static uintptr_t limit;
static unsigned migrations, queries;
#if defined(OWNED_MIXED_CONTROL) || defined(OWNED_ROOT_CONTROL)
#ifndef ROOT_RELOCATE_SYMBOL
#define ROOT_RELOCATE_SYMBOL "rootabi.RootRelocate"
#endif
extern void MixedRootRelocate(uint64_t,uint64_t,int64_t) __asm__(ROOT_RELOCATE_SYMBOL);
#endif
#ifdef OWNED_MIXED_CONTROL
static void *owned_retired[128];
#endif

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
#ifndef MORESTACK_SYMBOL
#define MORESTACK_SYMBOL "mehfn.coroMorestack"
#endif
uintptr_t policy(uint64_t, uintptr_t, uintptr_t) __asm__(MORESTACK_SYMBOL);
#ifndef MAX_STACK_RESERVE
#define MAX_STACK_RESERVE 4096
#endif
uintptr_t policy(uint64_t reserve, uintptr_t entry, uintptr_t old_limit) {
	if (limit || !old_limit || reserve < 768 || reserve > MAX_STACK_RESERVE ||
	    entry < (uintptr_t)active || entry >= moving_top || (entry & 15))
		fail("migration entry/limit/reserve ABI");
	size_t bytes = moving_top - entry, next_capacity = capacity;
	while (next_capacity < bytes + 8192 + (reserve>4096 ? reserve : 0))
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
#if defined(FRAME_ROOTS_CONTROL) && !defined(LLVM_CONTROL)
	RootRelocate(entry,moving_top,delta);
#endif
#if (defined(OWNED_MIXED_CONTROL) || defined(OWNED_ROOT_CONTROL)) && !defined(LLVM_CONTROL)
	MixedRootRelocate(entry,moving_top,delta);
#endif
	// Keep the stale-pointer control observable even when the C optimiser
	// removes ordinary stores immediately preceding free().
	volatile unsigned char *retired = active;
	for (size_t i=0; i<capacity; ++i) retired[i]=0xA5;
#ifdef OWNED_MIXED_CONTROL
	if(migrations>=128) fail("retired stack capacity");
	owned_retired[migrations]=active;
#else
	free(active);
#endif
	active = next; capacity = next_capacity; moving_top = next_top;
#ifdef STACK_BOUNDS_CHANGED
	STACK_BOUNDS_CHANGED();
#endif
#ifdef FRAME_ROOTS_CONTROL
	moving_cell = moving_top - 32;
#endif
	// Owned callbacks can reserve different frame sizes. Keep the same
	// pressure-test slack beyond their requested headroom, as production
	// growth does, rather than consuming that slack with the frame itself.
#ifdef OWNED_STACK_CONTROL
	limit = moved - reserve - 2048;
#else
	limit = moved - 2048;
#endif
	if (++migrations > 128) fail("excessive migrations");
	return moved;
}
static int64_t expected(int64_t n) { return 34 + 34*n + n*(n+1)/2; }
int main(void) {
#ifdef FRAME_ROOTS_CONTROL
	pid_t child = fork();
	if (child < 0) fail("fork");
	if (!child) { (void)Borrowed(0,NULL,0); _Exit(79); }
	int status = 0;
	if (waitpid(child,&status,0) != child || !WIFEXITED(status) || WEXITSTATUS(status) != 74)
		fail("borrowed nil diagnostic C boundary");
#endif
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
#ifdef FRAME_ROOTS_CONTROL
		struct root_cell node = {INT32_MAX,11,UINT64_C(0x8123456789abcdef)};
		uint64_t wanted = node.bits + 11*(n+1);
		if (Borrowed(n,&node,node.bits) != wanted ||
		    BorrowedStack(1,2,3,4,5,6,&node,n,node.bits) != wanted+21 ||
		    BorrowedFloat(n,&node,0.5,1.25) != 12.75+14*n || node.refs!=INT32_MAX)
			fail("borrowed pointer/stack argument ABI");
#endif
	}
#ifndef LLVM_CONTROL
	if (!queries) fail("missing stack checks");
	unsigned modes = 2;
#ifdef FRAME_ROOTS_CONTROL
	modes = 5;
#endif
	for (unsigned mode = 0; mode < modes; ++mode) {
		capacity = 65536; active = malloc(capacity);
		if (!active) fail("initial stack allocation");
		moving_top = (uintptr_t)active + capacity;
		uintptr_t bait = moving_top - 128;
#ifdef FRAME_ROOTS_CONTROL
		memset(coro,0,sizeof coro); memset(exec,0,sizeof exec);
		coro[0] = (uintptr_t)exec; current_coro = (uintptr_t)coro;
		moving_cell = moving_top - 32;
		*(struct root_cell *)moving_cell = (struct root_cell){INT32_MAX,11,bait};
#endif
		// The second case enters below the logical limit, exercising the
		// unsigned subtraction's borrow path before any user body executes.
		limit = moving_top - (mode ? 16 : 2048); migrations = 0;
		uint64_t result = run_moving(160,bait,mode);
		uint64_t wanted = mode ? bait : (uint64_t)expected(160);
#ifdef FRAME_ROOTS_CONTROL
		if (mode>=2) wanted = bait+11*161+(mode==3 ? 21 : 0);
		if (mode==4) { double fp = 12.75+14*160; memcpy(&wanted,&fp,sizeof wanted); }
		if (exec[ROOT_OFFSET/8]) fail("unbalanced frame root chain");
		if (((struct root_cell *)moving_cell)->bits!=bait || ((struct root_cell *)moving_cell)->refs!=INT32_MAX)
			fail("numeric payload relocation or borrowed ownership");
		current_coro=0;
#endif
		if (result != wanted || migrations < 2)
			fail("moved frames/arguments or numeric address lookalike");
		free(active); active = NULL; limit = 0;
#ifdef OWNED_MIXED_CONTROL
		for(unsigned i=0;i<migrations;++i) free(owned_retired[i]);
#endif
	}
	puts("native recursive stack: direct/mutual calls, GP/FP/stack arguments and repeated migration pass");
#else
	puts("LLVM recursive semantics: GP/FP/stack arguments and direct/mutual calls pass");
#endif
	return 0;
}

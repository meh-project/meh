#define _POSIX_C_SOURCE 200809L
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <errno.h>

// The O0 LLVM control retains literal-divisor trap blocks. Their existing
// runtime ABI is observed here: all benchmark divisors are nonzero, so reaching
// this hook is a failed control, never a successful runtime implementation.
void unexpected_division_trap(uint64_t file, int64_t line) __asm__("mehfn.divZero");
void unexpected_division_trap(uint64_t file, int64_t line)
{
	(void)file;
	fprintf(stderr,"unexpected division trap at Meh line %lld\n",(long long)line);
	exit(1);
}

typedef int64_t (*signed_fn)(int64_t);
typedef uint64_t (*unsigned_fn)(uint64_t);
typedef double (*double_fn)(double);
#define SIGNED(name) \
	extern int64_t native_##name(int64_t) __asm__("leaf." #name); \
	extern int64_t llvm_##name(int64_t) __asm__("mehfn.leaf." #name)
#define UNSIGNED(name) \
	extern uint64_t native_##name(uint64_t) __asm__("leaf." #name); \
	extern uint64_t llvm_##name(uint64_t) __asm__("mehfn.leaf." #name)
SIGNED(Locals); SIGNED(Sum); SIGNED(While); SIGNED(NoStep); SIGNED(LoopShadow);
SIGNED(WrapSigned); SIGNED(NarrowI32);
UNSIGNED(CallEightOdd); UNSIGNED(NarrowU8); UNSIGNED(Scramble); UNSIGNED(Quotient);
extern double native_FloatRecurrence(double) __asm__("leaf.FloatRecurrence");
extern double llvm_FloatRecurrence(double) __asm__("mehfn.leaf.FloatRecurrence");
struct workload {
	const char *name;
	signed_fn native_signed, llvm_signed;
	unsigned_fn native_unsigned, llvm_unsigned;
	double_fn native_double, llvm_double;
	uint64_t mask;
	int wide;
};
#define S(name,mask) {#name,native_##name,llvm_##name,0,0,0,0,mask,0}
#define U(name,mask) {#name,0,0,native_##name,llvm_##name,0,0,mask,0}
static const struct workload workloads[] = {
	S(Locals,127), S(Sum,127), S(While,127), S(NoStep,127), S(LoopShadow,127),
	U(CallEightOdd,127), S(WrapSigned,127), S(NarrowI32,UINT64_C(0xffffffff)), U(NarrowU8,65535),
	U(Scramble,65535), {"FloatRecurrence",0,0,0,0,native_FloatRecurrence,llvm_FloatRecurrence,127,0},
	U(Quotient,65535), {"QuotientWide",0,0,native_Quotient,llvm_Quotient,0,0,UINT64_MAX,1}
};
static uint64_t now(void) {
	struct timespec t;
	if (clock_gettime(CLOCK_MONOTONIC, &t)) { perror("clock_gettime"); exit(2); }
	return (uint64_t)t.tv_sec * UINT64_C(1000000000) + (uint64_t)t.tv_nsec;
}
static uint64_t run(const struct workload *w, int llvm, uint64_t count) {
	uint64_t total = 0;
	if (w->native_signed) {
		signed_fn function = llvm ? w->llvm_signed : w->native_signed;
		for (uint64_t i = 0; i < count; i++) total += (uint64_t)function((int64_t)(i & w->mask));
	} else if (w->native_unsigned && w->wide) {
		unsigned_fn function = llvm ? w->llvm_unsigned : w->native_unsigned;
		for (uint64_t i = 0; i < count; i++)
			total += function((i * UINT64_C(0x9e3779b97f4a7c15)) ^ (UINT64_C(1) << 63));
	} else if (w->native_unsigned) {
		unsigned_fn function = llvm ? w->llvm_unsigned : w->native_unsigned;
		for (uint64_t i = 0; i < count; i++) total += function(i & w->mask);
	} else {
		double_fn function = llvm ? w->llvm_double : w->native_double;
		for (uint64_t i = 0; i < count; i++) {
			double value = function((double)(i & w->mask));
			uint64_t bits;
			memcpy(&bits,&value,sizeof bits);
			total += bits;
		}
	}
	return total;
}
int main(int argc, char **argv) {
	if (argc != 4) { fprintf(stderr,"usage: compare WORKLOAD native|llvm ITERATIONS\n"); return 2; }
	const struct workload *w = 0;
	for (unsigned i = 0; i < sizeof workloads / sizeof workloads[0]; i++)
		if (!strcmp(argv[1],workloads[i].name)) w = &workloads[i];
	if (!w || (strcmp(argv[2],"native") && strcmp(argv[2],"llvm"))) return 2;
	char *end;
	errno = 0;
	uint64_t count = strtoull(argv[3],&end,10);
	if (errno || end == argv[3] || argv[3][0] == '-' || *end || !count) return 2;
	uint64_t expected = run(w,1,4096);
	if (run(w,0,4096) != expected) { fprintf(stderr,"checksum mismatch: %s\n",w->name); return 1; }
	uint64_t start = now();
	uint64_t result = run(w,!strcmp(argv[2],"llvm"),count);
	uint64_t elapsed = now() - start;
	printf("%s\t%s\t%llu\t%llu\t%llu\n", w->name, argv[2],
		(unsigned long long)count,(unsigned long long)elapsed,(unsigned long long)result);
	return 0;
}

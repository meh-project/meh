#include <stdio.h>
#include "results.h"

_Static_assert(sizeof(results_pair_result) == 16, "mixed register result layout");
_Static_assert(sizeof(results_triple_result) == 24, "memory result layout");
_Static_assert(offsetof(results_triple_result, f1) == 8, "memory result alignment");
_Static_assert(sizeof(results_floatPair_result) == 16, "SSE register result layout");

int main(void)
{
	uintptr_t host_sp;
	__asm__ volatile("mov %%rsp, %0" : "=r"(host_sp));
	register uintptr_t saved_r15 __asm__("r15") = host_sp;
	register uint64_t saved_bx __asm__("rbx") = 0x12;
	register uint64_t saved_r12 __asm__("r12") = 0x34;
	register uint64_t saved_r13 __asm__("r13") = 0x56;
	register uint64_t saved_r14 __asm__("r14") = 0x78;
	__asm__ volatile("" : "+r"(saved_r15), "+r"(saved_bx), "+r"(saved_r12), "+r"(saved_r13), "+r"(saved_r14));

	results_pair_result pair = results_Pair(39, 4.0);
	results_triple_result triple = results_Triple(1, 2, 3, 4, 5, 6, 21, 5.0);
	results_floatPair_result floating = results_FloatPair(1, 2, 3, 4, 5, 6, 7, 14, 5);

	__asm__ volatile("" : "+r"(saved_r15), "+r"(saved_bx), "+r"(saved_r12), "+r"(saved_r13), "+r"(saved_r14));
	if (saved_r15 != host_sp || saved_bx != 0x12 || saved_r12 != 0x34 || saved_r13 != 0x56 || saved_r14 != 0x78) {
		fputs("SysV callee-saved register changed\n", stderr);
		return 1;
	}
	if (pair.f0 != 42 || pair.f1 != 10.0 || !triple.f0 || triple.f1 != 42 || triple.f2 != 10.0 ||
	    floating.f0 != 42.0 || floating.f1 != 10.0) {
		fprintf(stderr, "Unexpected tuple results (%lld, %.1f), (%d, %lld, %.1f), (%.1f, %.1f)\n",
		    (long long)pair.f0, pair.f1, triple.f0, (long long)triple.f1, triple.f2, floating.f0, floating.f1);
		return 1;
	}
	puts("SysV tuple results and callee-saved registers passed");
	return 0;
}

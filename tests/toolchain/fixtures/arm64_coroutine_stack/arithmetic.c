#include <stdint.h>
#include <stdio.h>

#define DECL(n) extern uint64_t stack_arithmetic_##n(uint64_t, uint64_t)
DECL(0); DECL(1); DECL(2); DECL(3); DECL(4); DECL(5); DECL(6); DECL(7); DECL(8);
int main(void)
{
	uint64_t (*guards[])(uint64_t, uint64_t) = {
		stack_arithmetic_0, stack_arithmetic_1, stack_arithmetic_2,
		stack_arithmetic_3, stack_arithmetic_4, stack_arithmetic_5,
		stack_arithmetic_6, stack_arithmetic_7, stack_arithmetic_8};
	const uint64_t reservations[] = {768, 784, 17152, 33520, 33528, 66304, 16777983, 4095, 4096};
	const uint64_t values[] = {0, 1, 767, 768, 783, 784, 785, 4094, 4095, 4096,
		UINT64_C(0x7fffffffffffffff), UINT64_C(0x8000000000000000), UINT64_MAX - 1, UINT64_MAX};
	for (unsigned g = 0; g < sizeof guards / sizeof *guards; ++g) {
		for (unsigned i = 0; i < sizeof values / sizeof *values; ++i) {
			for (unsigned j = 0; j < sizeof values / sizeof *values; ++j) {
				uint64_t sp = values[i], limit = values[j], reserve = reservations[g];
				uint64_t expected = limit == 0 || (sp >= limit && sp - limit >= reserve);
				if (guards[g](sp, limit) != expected) {
					fprintf(stderr, "guard %u failed for SP %llu, limit %llu\n", g,
						(unsigned long long)sp, (unsigned long long)limit);
					return 1;
				}
			}
		}
	}
	puts("coroutine stack unsigned arithmetic passed");
	return 0;
}

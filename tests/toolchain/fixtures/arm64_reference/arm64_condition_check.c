#include <stdint.h>
#include <stdio.h>
#include <string.h>

#define DECL(g, n) extern uint64_t cond_##g##_##n(uint64_t, uint64_t);
#define GROUP(g) DECL(g,0) DECL(g,1) DECL(g,2) DECL(g,3) DECL(g,4) DECL(g,5)
GROUP(0) GROUP(1) GROUP(2) GROUP(3)
GROUP(not_0) GROUP(not_1) GROUP(not_2) GROUP(not_3)
GROUP(simple_0) GROUP(simple_1) GROUP(simple_2)
extern uint64_t parity_0_0(uint64_t), parity_0_1(uint64_t), parity_1_0(uint64_t), parity_1_1(uint64_t), cond_truth(uint64_t);
extern uint64_t cond_fast_truth(uint64_t);
extern uint64_t parity_not_0_0(uint64_t), parity_not_0_1(uint64_t), parity_not_1_0(uint64_t), parity_not_1_1(uint64_t);
#define ZERO(n) extern uint64_t cast_zero_##n##_0(uint64_t), cast_zero_##n##_1(uint64_t);
ZERO(0) ZERO(1) ZERO(2) ZERO(3) ZERO(4)
static uint64_t (*zero_casts[5][2])(uint64_t) = {
	{cast_zero_0_0, cast_zero_0_1}, {cast_zero_1_0, cast_zero_1_1},
	{cast_zero_2_0, cast_zero_2_1}, {cast_zero_3_0, cast_zero_3_1},
	{cast_zero_4_0, cast_zero_4_1}
};
#define LOGIC(g, n) extern uint64_t logic_##g##_##n(uint64_t, uint64_t, uint64_t *);
LOGIC(0, 0) LOGIC(0, 1) LOGIC(1, 0) LOGIC(1, 1)
static uint64_t (*logical[2][2])(uint64_t, uint64_t, uint64_t *) = {
	{logic_0_0, logic_0_1}, {logic_1_0, logic_1_1}
};
typedef uint64_t (*comparison)(uint64_t, uint64_t);
#define ROW(g) {cond_##g##_0, cond_##g##_1, cond_##g##_2, cond_##g##_3, cond_##g##_4, cond_##g##_5}
static comparison functions[4][6] = {ROW(0), ROW(1), ROW(2), ROW(3)};
static comparison negated_functions[4][6] = {ROW(not_0), ROW(not_1), ROW(not_2), ROW(not_3)};
static comparison simple_functions[3][6] = {ROW(simple_0), ROW(simple_1), ROW(simple_2)};

int check_conditions(void)
{
	uint64_t values[] = {0, 1, 2, 3, 7, 127, 128, 255, 256, UINT32_MAX,
		UINT64_C(0x80000000), UINT64_C(0x100000000), INT64_MAX,
		UINT64_C(0x8000000000000000), UINT64_C(0x8000000000000001), UINT64_MAX, UINT64_MAX - 1};
	for (size_t i = 0; i < sizeof values / sizeof *values; i++) {
		uint64_t a = values[i]; int64_t sa; memcpy(&sa, &a, sizeof sa);
		uint64_t simple_expected[3][6] = {
			{sa == -1, sa != -1, sa < -1, sa <= -1, sa > -1, sa >= -1},
			{sa == 7, sa != 7, sa < 7, sa <= 7, sa > 7, sa >= 7},
			{a == UINT64_MAX, a != UINT64_MAX, a < UINT64_MAX, a <= UINT64_MAX, a > UINT64_MAX, a >= UINT64_MAX}
		};
		for (int group = 0; group < 3; group++) {
			for (int op = 0; op < 6; op++) {
				if (simple_functions[group][op](a, 0) != simple_expected[group][op]) {
					fprintf(stderr, "simple RHS group %d op %d input %zu failed\n", group, op, i); return 1;
				}
			}
		}
		for (size_t cast = 0; cast < sizeof zero_casts / sizeof *zero_casts; cast++) {
			if (zero_casts[cast][0](a) != (a == 0) || zero_casts[cast][1](a) != (a != 0)) {
				fprintf(stderr, "zero cast %zu input %zu failed\n", cast, i); return 1;
			}
		}
		if (cond_truth(a) != (a != 0) || cond_fast_truth(a) != (a != 0) || parity_0_0(a) != !(a & 1) || parity_0_1(a) != (a & 1) ||
			parity_1_0(a) != !(a & 1) || parity_1_1(a) != (a & 1) ||
			parity_not_0_0(a) != (a & 1) || parity_not_0_1(a) != !(a & 1) ||
			parity_not_1_0(a) != (a & 1) || parity_not_1_1(a) != !(a & 1)) {
			fprintf(stderr, "truthiness/parity input %zu failed\n", i); return 1;
		}
		for (size_t j = 0; j < sizeof values / sizeof *values; j++) {
			uint64_t b = values[j]; int64_t sb; memcpy(&sb, &b, sizeof sb);
			for (int op = 0; op < 2; op++) {
				for (int inverse = 0; inverse < 2; inverse++) {
					uint64_t visits = 0;
					uint64_t result = op ? (a || b) : (a && b);
					if (logical[op][inverse](a, b, &visits) != (result ^ inverse) || visits != (op ? !a : !!a)) {
						fprintf(stderr, "logical op %d inverse %d inputs %zu/%zu failed\n", op, inverse, i, j); return 1;
					}
				}
			}
			uint64_t expected[2][6] = {{a == b, a != b, sa < sb, sa <= sb, sa > sb, sa >= sb},
				{a == b, a != b, a < b, a <= b, a > b, a >= b}};
			for (int group = 0; group < 4; group++) {
				for (int op = 0; op < 6; op++) {
					if (functions[group][op](a, b) != expected[group != 0][op] ||
						negated_functions[group][op](a, b) != !expected[group != 0][op]) {
						fprintf(stderr, "conditional group %d op %d inputs %zu/%zu failed\n", group, op, i, j); return 1;
					}
				}
			}
		}
	}
	return 0;
}

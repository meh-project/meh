#include <stdint.h>
#include <math.h>
#include <stdio.h>
#include <string.h>

#define DECLARE(n) extern double float_op_##n##_0(double, double), float_op_##n##_1(double, double), float_op_##n##_2(double, double), float_op_##n##_3(double, double), float_op_##n##_4(double, double)
DECLARE(0); DECLARE(1); DECLARE(2); DECLARE(3);
#define COMPARE(n) extern uint64_t float_cmp_##n(double, double)
COMPARE(0); COMPARE(1); COMPARE(2); COMPARE(3); COMPARE(4); COMPARE(5);
extern double float_half(double), float_mixed_0(int64_t, double), float_mixed_1(double, uint64_t);

static int same(double actual, double expected)
{
	if (isnan(expected)) return isnan(actual);
	uint64_t a, b; memcpy(&a, &actual, sizeof a); memcpy(&b, &expected, sizeof b);
	return a == b;
}

static double arithmetic(unsigned op, double left, double right)
{
	volatile double a = left, b = right;
	switch (op) { case 0: return a + b; case 1: return a - b; case 2: return a * b; default: return a / b; }
}

int check_floats(void)
{
	uint64_t patterns[] = {
		0, UINT64_C(0x8000000000000000), UINT64_C(0x3ff0000000000000), UINT64_C(0xbff0000000000000),
		UINT64_C(0x4000000000000000), UINT64_C(0xc000000000000000), UINT64_C(0x3fe0000000000000),
		UINT64_C(0x400921fb54442d18), 1, UINT64_C(0x8000000000000001), UINT64_C(0x0010000000000000),
		UINT64_C(0x7fefffffffffffff), UINT64_C(0x7ff0000000000000), UINT64_C(0xfff0000000000000),
		UINT64_C(0x7ff8123456789abc), UINT64_C(0x7ff0000000000001)
	};
	double (*operations[4][5])(double, double) = {
#define ROW(n) {float_op_##n##_0, float_op_##n##_1, float_op_##n##_2, float_op_##n##_3, float_op_##n##_4}
		ROW(0), ROW(1), ROW(2), ROW(3)
	};
	uint64_t (*comparisons[])(double, double) = {float_cmp_0, float_cmp_1, float_cmp_2, float_cmp_3, float_cmp_4, float_cmp_5};
	for (size_t i = 0; i < sizeof patterns / sizeof *patterns; i++) {
		double a; memcpy(&a, &patterns[i], sizeof a);
		if (!same(float_half(a), arithmetic(3, a, 2.0))) { fprintf(stderr, "floating half-scale input %zu failed\n", i); return 1; }
		for (size_t j = 0; j < sizeof patterns / sizeof *patterns; j++) {
			double b; memcpy(&b, &patterns[j], sizeof b);
			for (unsigned op = 0; op < 4; op++) {
				for (unsigned variant = 0; variant < 5; variant++) {
					double left = variant == 1 ? b : a, right = variant == 1 ? a : b;
					if (variant == 3) right = a;
					if (!same(operations[op][variant](a, b), arithmetic(op, left, right))) {
						fprintf(stderr, "floating op %u variant %u input %zu/%zu failed\n", op, variant, i, j); return 1;
					}
				}
			}
			uint64_t expected[] = {a == b, a != b, a < b, a <= b, a > b, a >= b};
			for (size_t op = 0; op < sizeof comparisons / sizeof *comparisons; op++) {
				if (comparisons[op](a, b) != expected[op]) { fprintf(stderr, "floating compare %zu input %zu/%zu failed\n", op, i, j); return 1; }
			}
		}
		int64_t signed_values[] = {0, 1, -1, INT64_MIN, INT64_MAX, 16777217};
		uint64_t unsigned_values[] = {0, 1, UINT64_MAX, UINT64_C(0x8000000000000000), 16777217};
		for (size_t j = 0; j < sizeof signed_values / sizeof *signed_values; j++) {
			if (!same(float_mixed_0(signed_values[j], a), arithmetic(1, (double)signed_values[j], a))) { fprintf(stderr, "mixed signed floating input %zu/%zu failed\n", i, j); return 1; }
		}
		for (size_t j = 0; j < sizeof unsigned_values / sizeof *unsigned_values; j++) {
			if (!same(float_mixed_1(a, unsigned_values[j]), arithmetic(0, a, (double)unsigned_values[j]))) { fprintf(stderr, "mixed unsigned floating input %zu/%zu failed\n", i, j); return 1; }
		}
	}
	return 0;
}

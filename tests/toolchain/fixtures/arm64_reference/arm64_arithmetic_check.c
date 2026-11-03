#include <inttypes.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

#define DECLARE(n) \
	extern int64_t arithmetic_q##n(int64_t); \
	extern int64_t arithmetic_r##n(int64_t)
DECLARE(0); DECLARE(1); DECLARE(2); DECLARE(3); DECLARE(4);
DECLARE(5); DECLARE(6); DECLARE(7); DECLARE(8); DECLARE(9);
extern int64_t arithmetic_madd(void);
/* Generated adapters map C operands to x9/x0. */
extern int64_t arithmetic_safe_add(int64_t, int64_t);
extern int64_t arithmetic_safe_sub(int64_t, int64_t);
extern int64_t arithmetic_safe_mul(int64_t, int64_t);
extern uint64_t nil_guard_0(uint64_t);
extern uint64_t nil_guard_1(uint64_t, uint64_t);

int check_arithmetic(void)
{
	if (nil_guard_0(UINT64_MAX) != UINT64_MAX || nil_guard_1(37, UINT64_MAX) != 37) {
		fprintf(stderr, "nil guard changed a successful receiver or result\n");
		return 1;
	}
	static const struct {
		int64_t divisor;
		int64_t (*quotient)(int64_t);
		int64_t (*remainder)(int64_t);
	} cases[] = {
#define ROW(n, d) {d, arithmetic_q##n, arithmetic_r##n}
		ROW(0, 2), ROW(1, 4), ROW(2, 8), ROW(3, 1024),
		ROW(4, INT64_C(4611686018427387904)), ROW(5, 3),
		ROW(6, 5), ROW(7, 7), ROW(8, 10), ROW(9, 15)
	};
	static const int64_t edges[] = {
		INT64_MIN, INT64_MIN + 1, -INT64_C(4611686018427387904),
		-INT64_C(2147483648), -1025, -1024, -1023, -20, -19, -18,
		-11, -10, -9, -8, -7, -6, -5, -4, -3, -2, -1, 0,
		1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 18, 19, 20,
		1023, 1024, 1025, INT64_C(2147483648), INT64_MAX - 1, INT64_MAX
	};
	uint64_t state = UINT64_C(0x8430e9c157ab2d6f);
	for (size_t row = 0; row < sizeof cases / sizeof *cases; row++) {
		for (size_t i = 0; i < sizeof edges / sizeof *edges + 4096; i++) {
			int64_t value;
			if (i < sizeof edges / sizeof *edges) value = edges[i];
			else {
				state = state * UINT64_C(6364136223846793005) + 1;
				memcpy(&value, &state, sizeof value);
			}
			int64_t d = cases[row].divisor;
			if (cases[row].quotient(value) != value / d ||
				cases[row].remainder(value) != value % d) {
				fprintf(stderr, "constant division: value=%" PRId64 " divisor=%" PRId64 "\n", value, d);
				return 1;
			}
		}
	}
	int64_t (*checked[])(int64_t, int64_t) = {
		arithmetic_safe_add, arithmetic_safe_sub, arithmetic_safe_mul
	};
	for (size_t op = 0; op < 3; op++) {
		for (size_t i = 0; i < sizeof edges / sizeof *edges; i++) {
			for (size_t j = 0; j < sizeof edges / sizeof *edges; j++) {
				__int128 a = edges[i], b = edges[j];
				__int128 result = op == 0 ? a + b : op == 1 ? a - b : a * b;
				if (result < INT64_MIN || result > INT64_MAX) continue;
				if (checked[op](edges[i], edges[j]) != (int64_t)result) {
					fprintf(stderr, "checked arithmetic: operation=%zu\n", op);
					return 1;
				}
			}
		}
	}
	return arithmetic_madd() != 38;
}

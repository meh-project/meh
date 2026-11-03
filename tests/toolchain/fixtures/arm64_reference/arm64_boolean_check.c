#include <stdint.h>
#include <stdio.h>

extern uint64_t short_and(uint64_t, uint64_t, uint64_t *);
extern uint64_t short_or(uint64_t, uint64_t, uint64_t *);
extern uint64_t short_fast_and(uint64_t, uint64_t, uint64_t *);
extern uint64_t short_fast_or(uint64_t, uint64_t, uint64_t *);

int check_boolean(void)
{
	uint64_t values[] = {0, 1, 2, UINT64_MAX};
	uint64_t (*functions[])(uint64_t, uint64_t, uint64_t *) = {short_and, short_or, short_fast_and, short_fast_or};
	for (int variant = 0; variant < 4; variant++) {
		int is_or = variant % 2;
		for (size_t i = 0; i < sizeof values / sizeof *values; i++) {
			for (size_t j = 0; j < sizeof values / sizeof *values; j++) {
				uint64_t calls = 0, left = values[i], right = values[j];
				int evaluate_right = is_or ? left == 0 : left != 0;
				uint64_t actual = functions[variant](left, right, &calls);
				uint64_t expected = evaluate_right ? right : left;
				if (actual != expected || calls != (uint64_t)evaluate_right) {
					fprintf(stderr, "short-circuit variant %d operands %zu/%zu failed\n", variant, i, j); return 1;
				}
			}
		}
	}
	return 0;
}

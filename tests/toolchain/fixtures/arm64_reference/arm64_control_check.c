#include <stdint.h>
#include <stdio.h>

extern uint64_t control_choose(uint64_t), control_loop(uint64_t);

int check_control(void)
{
	uint64_t values[] = {0, 1, 2, INT64_MAX, UINT64_C(0x8000000000000000), UINT64_MAX};
	for (size_t i = 0; i < sizeof values / sizeof *values; i++) {
		if (control_choose(values[i]) != values[i]) {
			fprintf(stderr, "unconditional forward jump input %zu failed\n", i); return 1;
		}
	}
	for (uint64_t limit = 0; limit <= 64; limit++) {
		if (control_loop(limit) != limit * (limit + 1) / 2) {
			fprintf(stderr, "unconditional loop limit %llu failed\n", (unsigned long long)limit); return 1;
		}
	}
	return 0;
}

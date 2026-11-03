#include <stdint.h>
#include <stdio.h>
#include <string.h>

extern void meh_relocate_context(uint64_t *, uint64_t, uint64_t, int64_t);

int main(void)
{
#if defined(__aarch64__)
	const unsigned registers = 10, stack = 10, frame = 11;
#else
	const unsigned registers = 6, stack = 6;
#endif
	const uint64_t low = 0x1000, high = 0x2000;
	const uint64_t values[] = {0, 0xfff, 0x1000, 0x1001, 0x1fff, 0x2000,
		0x2001, UINT64_MAX, UINT64_C(1) << 63};
	const int64_t deltas[] = {0, 0x4000, -0x800, INT64_MIN, INT64_MAX};
	for (unsigned d = 0; d < sizeof(deltas) / sizeof(*deltas); ++d) {
		for (unsigned v = 0; v < sizeof(values) / sizeof(*values); ++v) {
			uint64_t actual[32], expected[32];
			for (unsigned i = 0; i < 32; ++i)
				actual[i] = values[(v + i) % (sizeof(values) / sizeof(*values))];
			actual[stack] = 0x1800;
#if defined(__aarch64__)
			actual[frame] = 0x1900;
#else
			/* Linux's separately saved TLS stack limit follows the PC. */
			actual[8] = 0x1000;
#endif
			memcpy(expected, actual, sizeof(actual));
			for (unsigned i = 0; i < registers; ++i)
				if (expected[i] >= low && expected[i] < high)
					expected[i] += (uint64_t)deltas[d];
			expected[stack] += (uint64_t)deltas[d];
#if defined(__aarch64__)
			expected[frame] += (uint64_t)deltas[d];
#elif TEST_LINUX_CONTEXT
			expected[8] += (uint64_t)deltas[d];
#endif
			meh_relocate_context(actual, low, high, deltas[d]);
			if (memcmp(actual, expected, sizeof(actual)) != 0) {
				fprintf(stderr, "context relocation differs for value %u, delta %u\n", v, d);
				return 1;
			}
		}
	}
	puts("context relocation boundary and signed-delta checks passed");
	return 0;
}

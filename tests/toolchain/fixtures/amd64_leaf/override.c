#include <stdint.h>

unsigned weighted_override_hits;
uint64_t trace_order;
uint64_t trace_expected(uint64_t value)
{
	trace_order = trace_order * 10 + value;
	return value;
}
uint64_t weighted_expected(uint64_t a, uint64_t b, uint64_t c, uint64_t d,
	uint64_t e, uint64_t f, uint64_t g, uint64_t h)
{
	weighted_override_hits++;
	return a + (b << 1) + (c << 2) + (d << 3) + (e << 4) + (f << 5) + (g << 6) + (h << 7);
}

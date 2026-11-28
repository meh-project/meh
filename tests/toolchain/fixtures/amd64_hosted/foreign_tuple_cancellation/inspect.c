#include <string.h>
#include "meh_bridge.h"

void inspectText(char *text, meh_list *data, int64_t a, int64_t b, int64_t c, int64_t d,
	double scale, int64_t number, meh_ret_inspectText *out)
{
	// Use more stack than the coroutine's configured initial stack.
	volatile unsigned char scratch[65536];
	size_t last = (uint64_t)number & (sizeof scratch - 1);
	scratch[0] = 1;
	scratch[last] = 2;
	out->f0 = number;
	out->f1 = strcmp(text, "text value") || !data || data->length != 8 ||
		a != 1 || b != 2 || c != 3 || d != 4 || scale != 1.5 ||
		scratch[0] + scratch[last] != 3 ? "incorrect arguments" : text;
}

#include "meh_bridge.h"

int64_t inspectRouters(meh_list *routers, int64_t index)
{
	// Use more than the coroutine's initial stack.
	volatile unsigned char scratch[65536];
	uint64_t last = (uint64_t)index & (sizeof scratch - 1);
	scratch[0] = 1;
	scratch[last] = 2;
	if (!routers || routers->length != 1 || !routers->items || !routers->items[0] ||
	    scratch[0] + scratch[last] != 3)
		return -1;
	return index;
}

char *inspectStrings(char *label, meh_list *values, int64_t index)
{
	if (!label || label[0] != 'c' || !values || values->length != 2 ||
	    !values->items || !values->items[0] || !values->items[1] || index != 73)
		return "incorrect arguments";
	return "checked strings";
}

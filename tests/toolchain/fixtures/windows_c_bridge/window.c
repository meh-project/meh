#include "meh_bridge.h"

int64_t windowNameLength(char *name)
{
	int64_t length = 0;
	while (name[length] != '\0') { ++length; }
	return length;
}

void windowOpen(char *name, int64_t width, int64_t height, bool focus, meh_ret_windowOpen *out)
{
	*out = (meh_ret_windowOpen){.f1 = "window refused focus"};
	if (width == 100 && height == 200 && focus && name[0] == 'p' && windowNameLength(name) == 5)
		*out = (meh_ret_windowOpen){.f0 = 42};
}

void windowSigned(int64_t value, meh_ret_windowSigned *out)
{
	*out = (meh_ret_windowSigned){.f0 = value * 2};
}

int64_t windowRouterCount(uint64_t handle, meh_list *routers)
{
	if ((handle != 42 && handle != 0) || routers == NULL) { return -1; }
	return routers->length;
}

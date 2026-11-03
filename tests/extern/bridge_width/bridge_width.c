#include <stddef.h>
#include <stdint.h>

#include "meh_bridge.h"

_Static_assert(sizeof(BridgeWidths) == 32, "bridge width struct size");
_Static_assert(offsetof(BridgeWidths, signed8) == 0, "signed8 offset");
_Static_assert(offsetof(BridgeWidths, unsigned16) == 8, "unsigned16 offset");
_Static_assert(offsetof(BridgeWidths, ratio) == 16, "ratio offset");
_Static_assert(offsetof(BridgeWidths, signed32) == 24, "signed32 offset");
_Static_assert(sizeof(meh_ret_BridgeWidthResults) == 32, "bridge result size");
_Static_assert(offsetof(meh_ret_BridgeWidthResults, f0) == 0, "result signed8 offset");
_Static_assert(offsetof(meh_ret_BridgeWidthResults, f1) == 8, "result unsigned16 offset");
_Static_assert(offsetof(meh_ret_BridgeWidthResults, f2) == 16, "result ratio offset");
_Static_assert(offsetof(meh_ret_BridgeWidthResults, f3) == 24, "result signed32 offset");

int64_t CheckBridgeWidths(int64_t signed8, uint64_t unsigned16, double ratio, int64_t signed32)
{
	return signed8 + unsigned16 + (int64_t)(ratio * 100) + signed32;
}

void BridgeWidthResults(meh_ret_BridgeWidthResults *out)
{
	out->f0 = -42;
	out->f1 = 60000;
	out->f2 = 3.25;
	out->f3 = -1000000;
}

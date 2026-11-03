#include <stdint.h>
#include "meh_bridge.h"

int64_t ReadRegister(RegHolder h) {
	return h.register_ + h.value;
}

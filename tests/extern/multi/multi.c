#include <stdint.h>
#include <stddef.h>
#include "meh_bridge.h"

// Multi-value externs fill an out-struct: the bridge declares meh_ret_<name>
// and a void <name>(..., meh_ret_<name> *out) prototype. A NULL error field
// must become a nil error on the Meh side.

void Divide(int64_t a, int64_t b, meh_ret_Divide *out) {
	if (b == 0) {
		out->f0 = 0;
		out->f1 = "division by zero";
		return;
	}
	out->f0 = a / b;
	out->f1 = NULL;
}

void Pair(meh_ret_Pair *out) {
	out->f0 = 42;
	out->f1 = "hello";
}

void Stats(meh_ret_Stats *out) {
	out->f0 = 7;
	out->f1 = 3.5;
	out->f2 = 1;
}

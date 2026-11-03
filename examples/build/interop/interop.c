#include <stdint.h>
#include "meh_bridge.h"

typedef struct { int32_t refcount; int64_t X; int64_t Y; } meh_point;

int64_t sum_list(meh_list *l) {
	int64_t total = 0;
	for (int64_t i = 0; i < l->length; ++i) total += l->items[i];
	return total;
}

meh_list *make_ints(void) {
	int64_t *items = (int64_t *)meh_alloc_bytes(3 * sizeof(int64_t));
	items[0] = 10;
	items[1] = 20;
	items[2] = 30;
	return meh_list_new(3, items);
}

meh_point *make_point(void) {
	meh_point *p = (meh_point *)meh_alloc(sizeof(meh_point));
	p->X = 40;
	p->Y = 2;
	return p;
}

void *make_chan(void) { return meh_chan_new(8, 0); }

#include <stdint.h>
#include <stddef.h>
#include <string.h>
#include "meh_bridge.h"

// Returns a C-constructed list of managed strings. The elements are owned
// meh_str objects; the Meh side adopts the list and releases each element with
// the statically-known string release stub when it frees the list.
meh_list *Greetings(void) {
	const char *words[3] = {"hello", "world", "meh"};
	int64_t *items = (int64_t *)meh_alloc_bytes(3 * sizeof(int64_t));
	for (int i = 0; i < 3; ++i) {
		meh_str *s = meh_str_new(words[i], strlen(words[i]));
		items[i] = (int64_t)(intptr_t)s;
	}
	return meh_list_new(3, items);
}

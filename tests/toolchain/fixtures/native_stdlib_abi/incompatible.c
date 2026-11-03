#include <stdint.h>

/* Interpose one real imported ABI function, keeping every other symbol and
 * ownership operation in the actual runtime/standard-library pair. */
extern int64_t original(void) __asm__(ABI_SYMBOL);
static int64_t incompatible(void) { return 0; }

__attribute__((used, section("__DATA,__interpose")))
static const struct { const void *replacement; const void *replacee; } interpose = {
	(const void *)incompatible, (const void *)original
};

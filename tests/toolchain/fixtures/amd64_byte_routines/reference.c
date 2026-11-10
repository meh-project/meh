#include <stdint.h>
#include <string.h>

/* LLVM's current extern lowering uses word results for narrow Meh scalars.
 * Keep this semantic reference independent of its known signed-int C ABI gap.
 * Native routines are checked directly against libc without this adapter. */
int64_t mehByteCompare(uint64_t left,uint64_t right,uint64_t count)
{
	return memcmp((const void *)(uintptr_t)left,(const void *)(uintptr_t)right,(size_t)count);
}

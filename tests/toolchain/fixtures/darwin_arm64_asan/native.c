#include <stdint.h>
#include <stdlib.h>
#include <string.h>

static const char copy_source[] = "ASan safe memcpy";

uint64_t darwinAsanAlloc(uint64_t size)
{
	return (uint64_t)(uintptr_t)malloc((size_t)size);
}

void darwinAsanRelease(uint64_t address)
{
	free((void *)(uintptr_t)address);
}

uint64_t darwinAsanCopyLength(void)
{
	return (uint64_t)(sizeof(copy_source) - 1);
}

int64_t darwinAsanCopyMatches(uint64_t address)
{
	return memcmp((const void *)(uintptr_t)address, copy_source,
		sizeof(copy_source) - 1) == 0;
}

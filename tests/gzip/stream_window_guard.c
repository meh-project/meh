#include <stdint.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>

// Protect both ends of the actual 32 KiB history ring.
uint64_t gzipWindowGuardAlloc(void)
{
	long page = sysconf(_SC_PAGESIZE);
	if (page <= 0 || 32768 % page != 0) return 0;
	size_t size = 32768 + (size_t)page * 2;
	void *base = mmap(0, size, PROT_NONE, MAP_PRIVATE | MAP_ANON, -1, 0);
	if (base == MAP_FAILED) return 0;
	void *window = (char *)base + page;
	if (mprotect(window, 32768, PROT_READ | PROT_WRITE)) {
		munmap(base, size);
		return 0;
	}
	return (uint64_t)(uintptr_t)window;
}

void gzipWindowGuardFree(uint64_t address)
{
	long page = sysconf(_SC_PAGESIZE);
	munmap((char *)(uintptr_t)address - page, 32768 + (size_t)page * 2);
}

void gzipWindowGuardReset(uint64_t window, uint64_t model, uint64_t seed)
{
	memcpy((void *)(uintptr_t)window, (const void *)(uintptr_t)seed, 32768);
	memcpy((void *)(uintptr_t)model, (const void *)(uintptr_t)seed, 32768);
}

int64_t gzipWindowGuardCompare(uint64_t window, uint64_t model)
{
	return memcmp((const void *)(uintptr_t)window, (const void *)(uintptr_t)model, 32768);
}

#include <stdint.h>
#include <sys/mman.h>
#include <unistd.h>

// End each input at an inaccessible page to detect speculative tail reads.
uint64_t gzipGuardAlloc(uint64_t count)
{
	long page = sysconf(_SC_PAGESIZE);
	if (page <= 0 || count == 0 || count > (uint64_t)page / 2) return 0;
	void *base = mmap(0, (size_t)page * 2, PROT_READ | PROT_WRITE,
		MAP_PRIVATE | MAP_ANON, -1, 0);
	if (base == MAP_FAILED) return 0;
	if (mprotect((char *)base + page, (size_t)page, PROT_NONE)) {
		munmap(base, (size_t)page * 2);
		return 0;
	}
	return (uint64_t)(uintptr_t)((char *)base + page - count);
}

void gzipGuardFree(uint64_t address)
{
	long page = sysconf(_SC_PAGESIZE);
	uintptr_t base = (uintptr_t)address / (uintptr_t)page * (uintptr_t)page;
	munmap((void *)base, (size_t)page * 2);
}

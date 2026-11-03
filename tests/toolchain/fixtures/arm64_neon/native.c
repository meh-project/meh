#include <stdint.h>
#include <sys/mman.h>
#include <unistd.h>

// Keep the last valid word immediately before an inaccessible page. Counts in
// the fixture fit within half a page, so rounding down recovers the mapping.
uint64_t neonGuardAlloc(uint64_t count)
{
	long page = sysconf(_SC_PAGESIZE);
	if (page <= 0 || !count || count > (uint64_t)page / 16) return 0;
	void *base = mmap(0, (size_t)page * 2, PROT_READ | PROT_WRITE,
		MAP_PRIVATE | MAP_ANON, -1, 0);
	if (base == MAP_FAILED) return 0;
	if (mprotect((char *)base + page, (size_t)page, PROT_NONE)) {
		munmap(base, (size_t)page * 2);
		return 0;
	}
	return (uint64_t)(uintptr_t)((char *)base + page - count * 8);
}

void neonGuardFree(uint64_t address)
{
	long page = sysconf(_SC_PAGESIZE);
	uintptr_t base = (uintptr_t)address / (uintptr_t)page * (uintptr_t)page;
	munmap((void *)base, (size_t)page * 2);
}

uint64_t neonSetRounding(uint64_t mode)
{
	uint64_t previous;
	__asm__ volatile("mrs %0, fpcr" : "=r"(previous));
	uint64_t next = (previous & ~(UINT64_C(3) << 22)) | ((mode & 3) << 22);
	__asm__ volatile("msr fpcr, %0" : : "r"(next) : "memory");
	return previous;
}

void neonRestoreFPCR(uint64_t previous)
{
	__asm__ volatile("msr fpcr, %0" : : "r"(previous) : "memory");
}

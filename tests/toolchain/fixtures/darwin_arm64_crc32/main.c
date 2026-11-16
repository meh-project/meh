#define _GNU_SOURCE
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>

extern uint64_t meh_crc32_ieee_native(const unsigned char *, uint64_t);
extern uint64_t meh_crc32_ieee_update_native(const unsigned char *, uint64_t, uint64_t);

static uint32_t reference(const unsigned char *data, size_t length, uint32_t crc)
{
	for (size_t i = 0; i < length; ++i) {
		crc ^= data[i];
		for (unsigned bit = 0; bit < 8; ++bit)
			crc = (crc >> 1) ^ (UINT32_C(0xEDB88320) & (0U - (crc & 1U)));
	}
	return crc;
}

static int check(const unsigned char *data, size_t length)
{
	static const uint64_t seeds[] = {0, UINT32_MAX, 0x12345678, 0x80000000, UINT64_C(0xABCD12345678)};
	uint32_t expected = ~reference(data, length, UINT32_MAX);
	if (meh_crc32_ieee_native(data, length) != expected) {
		fprintf(stderr, "CRC one-shot mismatch: length=%zu\n", length);
		return 1;
	}
	for (size_t i = 0; i < sizeof seeds / sizeof seeds[0]; ++i) {
		expected = reference(data, length, (uint32_t)seeds[i]);
		uint64_t actual = meh_crc32_ieee_update_native(data, length, seeds[i]);
		if (actual != expected) {
			fprintf(stderr, "CRC update mismatch: length=%zu seed=%llx\n", length, (unsigned long long)seeds[i]);
			return 1;
		}
		// Include empty chunks and both sides of the 4096-byte batch boundary.
		size_t splits[] = {0, length / 3, length < 4095 ? length : 4095, length < 4096 ? length : 4096, length};
		for (size_t j = 0; j < sizeof splits / sizeof splits[0]; ++j) {
			size_t split = splits[j];
			actual = meh_crc32_ieee_update_native(data, split, seeds[i]);
			actual = meh_crc32_ieee_update_native(data + split, length - split, actual);
			if (actual != expected) {
				fprintf(stderr, "CRC split mismatch: length=%zu split=%zu seed=%llx\n", length, split, (unsigned long long)seeds[i]);
				return 1;
			}
		}
	}
	return 0;
}

int main(void)
{
	unsigned char data[32768 + 32];
	uint32_t state = UINT32_C(0x37A6D819);
	for (size_t i = 0; i < sizeof data; ++i) {
		state ^= state << 13; state ^= state >> 17; state ^= state << 5;
		data[i] = (unsigned char)state;
	}
	if (meh_crc32_ieee_native((const unsigned char *)"123456789", 9) != UINT32_C(0xCBF43926)) return 1;
	for (size_t offset = 0; offset < 32; ++offset) {
		for (size_t length = 0; length <= 64; ++length)
			if (check(data + offset, length)) return 1;
		for (size_t boundary = 4096; boundary <= 8192; boundary += 4096)
			for (size_t length = boundary - 32; length <= boundary + 32; ++length)
				if (check(data + offset, length)) return 1;
		if (check(data + offset, 32768)) return 1;
	}
	long page = sysconf(_SC_PAGESIZE);
	if (page <= 0) return 1;
	size_t usable = ((8192 + (size_t)page - 1) / (size_t)page) * (size_t)page;
	size_t mapped = usable + 2 * (size_t)page;
	unsigned char *memory = mmap(NULL, mapped, PROT_NONE, MAP_PRIVATE | MAP_ANON, -1, 0);
	if (memory == MAP_FAILED) { perror("CRC mmap"); return 1; }
	if (mprotect(memory + page, usable, PROT_READ | PROT_WRITE)) { perror("CRC mprotect"); munmap(memory, mapped); return 1; }
	for (size_t i = 0; i < usable; ++i) memory[page + i] = data[i % sizeof data];
	int failed = 0;
	for (size_t length = 0; length <= usable; ++length) {
		if (length > 64 && length + 32 < usable &&
			(length < 4064 || length > 4128) && (length < 8160 || length > 8224)) continue;
		// Guard both underreads and overreads, including pointers at the guard
		// itself for zero-length calls, which must not dereference the pointer.
		if (check(memory + page, length) || check(memory + page + usable - length, length)) { failed = 1; break; }
	}
	if (munmap(memory, mapped)) { perror("CRC munmap"); return 1; }
	uint64_t seed = UINT64_C(0xABCD12345678);
	if (meh_crc32_ieee_native(NULL, 0) || meh_crc32_ieee_native(NULL, 4096) ||
		meh_crc32_ieee_update_native(NULL, 0, seed) != (uint32_t)seed ||
		meh_crc32_ieee_update_native(NULL, 4096, seed) != (uint32_t)seed) return 1;
	if (failed) return 1;
	puts("runtime IEEE CRC32: independent reference, seeds, splits, alignment and guards pass");
	return 0;
}

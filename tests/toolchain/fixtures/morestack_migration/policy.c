#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static unsigned char emergency[262144] __attribute__((aligned(16)));
static unsigned char image[4096] __attribute__((aligned(16)));
uintptr_t original_sp, expected_sp, expected_fp;
static unsigned copies;
extern unsigned probe(void);

uintptr_t meh_tls_alt_stack_get(void) { return (uintptr_t)emergency; }
#if defined(__APPLE__)
uintptr_t policy(uint64_t reserve, uintptr_t entry, uint64_t limit) __asm__("_mehfn.coroMorestack");
#else
static uintptr_t tls_limit = 0x888;
static unsigned tls_transitions;
uintptr_t meh_tls_stack_limit_get(void) { return tls_limit; }
void meh_tls_stack_limit_set(uintptr_t value)
{
	if ((tls_transitions == 0 && (tls_limit != 0x888 || value != 0)) ||
	    (tls_transitions == 1 && (tls_limit != 0 || value != 0x999)) || tls_transitions > 1)
		abort();
	tls_limit = value;
	++tls_transitions;
}
uintptr_t policy(uint64_t reserve, uintptr_t entry, uint64_t limit) __asm__("mehfn.coroMorestack");
#endif
uintptr_t policy(uint64_t reserve, uintptr_t entry, uint64_t limit)
{
	if (reserve != 0x111 || limit != 0x888 || ((uintptr_t)__builtin_frame_address(0) & 15)) abort();
#if defined(__aarch64__)
	uintptr_t top = original_sp + 112;
	uintptr_t fp = original_sp;
#else
	uintptr_t top = original_sp + 64;
	uintptr_t fp = original_sp + 48;
#endif
	if (entry >= top || top - entry > 2048) abort();
	memset(image, 0xA5, sizeof image);
	uintptr_t moved = (uintptr_t)(image + 1024);
	// Arena penetration copies exactly [entrySp, oldTop), with no spill prefix.
	memcpy((void *)moved, (void *)entry, top - entry);
	intptr_t delta = moved - entry;
	// Match the runtime's relocation of the FP stored at the entry anchor.
	*(uintptr_t *)moved += delta;
	expected_sp = original_sp + delta;
	expected_fp = fp + delta;
	++copies;
#if !defined(__APPLE__)
	meh_tls_stack_limit_set(0x999);
#endif
	return moved;
}

int main(void)
{
	unsigned status = probe();
#if !defined(__APPLE__)
	if (tls_limit != 0x999 || tls_transitions != 2) abort();
#endif
	if (status || copies != 1) {
		fprintf(stderr, "morestack migration: failures=0x%x copies=%u\n", status, copies);
		return 1;
	}
	puts("morestack migration: saved registers, SP, FP, frame contents and call contract pass");
	return 0;
}

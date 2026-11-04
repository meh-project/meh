#define _GNU_SOURCE
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <ucontext.h>

extern uintptr_t meh_uc_pc(uintptr_t), meh_uc_sp(uintptr_t), meh_uc_fp(uintptr_t);
extern void meh_uc_set_sp(uintptr_t, uintptr_t), meh_uc_set_fp(uintptr_t, uintptr_t);
extern void meh_uc_set_stack_limit(uintptr_t, uintptr_t);
extern uintptr_t meh_tls_stack_limit_get(void);

int check_signal_context(void)
{
	ucontext_t context, expected;
	memset(&context, 0, sizeof(context));
	context.uc_mcontext.gregs[REG_RIP] = 0x123456789abc;
	context.uc_mcontext.gregs[REG_RSP] = 0x23456789abcd;
	context.uc_mcontext.gregs[REG_RBP] = 0x3456789abcde;
	memcpy(&expected, &context, sizeof(context));
	uintptr_t address = (uintptr_t)&context;
	if (meh_uc_pc(address) != (uintptr_t)context.uc_mcontext.gregs[REG_RIP] ||
		meh_uc_sp(address) != (uintptr_t)context.uc_mcontext.gregs[REG_RSP] ||
		meh_uc_fp(address) != (uintptr_t)context.uc_mcontext.gregs[REG_RBP] ||
		memcmp(&context, &expected, sizeof(context))) {
		fputs("signal context getters disagree with native ucontext_t\n", stderr); return 1;
	}
	meh_uc_set_sp(address, 0x456789abcdef);
	meh_uc_set_fp(address, 0x56789abcdef0);
	expected.uc_mcontext.gregs[REG_RSP] = 0x456789abcdef;
	expected.uc_mcontext.gregs[REG_RBP] = 0x56789abcdef0;
	meh_uc_set_stack_limit(address, 0x6789abcdef01);
	if (memcmp(&context, &expected, sizeof(context)) || meh_tls_stack_limit_get() != 0x6789abcdef01) {
		fputs("signal context setters disagree with native ucontext_t or TLS\n", stderr); return 1;
	}
	return 0;
}

extern void meh_relocate_frame_chain(uintptr_t, uintptr_t, uintptr_t, uintptr_t, intptr_t);

int check_frame_chain(void)
{
	const struct { size_t old_start, new_start; } cases[] = {{8, 40}, {40, 8}};
	for (size_t test = 0; test < sizeof(cases) / sizeof(cases[0]); ++test) {
		uintptr_t image[64], expected[64];
		for (size_t i = 0; i < 64; ++i) image[i] = 0xa5a50000 + i;
		uintptr_t *old = image + cases[test].old_start;
		uintptr_t *moved = image + cases[test].new_start;
		old[2] = (uintptr_t)&old[7];
		old[7] = (uintptr_t)&old[13];
		old[13] = 0;
		// An identical scalar outside the chain must retain its original bits.
		old[3] = (uintptr_t)&old[7];
		memcpy(moved, old, 16 * sizeof(*old));
		memcpy(expected, image, sizeof(image));
		expected[cases[test].new_start + 2] = (uintptr_t)&moved[7];
		expected[cases[test].new_start + 7] = (uintptr_t)&moved[13];
		intptr_t delta = (char *)moved - (char *)old;
		meh_relocate_frame_chain((uintptr_t)old, (uintptr_t)&old[2],
			(uintptr_t)&old[16], (uintptr_t)&moved[16], delta);
		if (memcmp(image, expected, sizeof(image))) {
			fprintf(stderr, "frame chain disagrees with expected relocation for delta %ld\n", (long)delta);
			return 1;
		}
	}
	return 0;
}

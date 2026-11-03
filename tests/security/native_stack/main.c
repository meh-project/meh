#include <stdint.h>
#include <stdio.h>
#include <string.h>

extern uintptr_t darwin_grow(void *, uintptr_t, uintptr_t) __asm__("_meh_stack_grow_more");
extern uintptr_t linux_grow(void *, uintptr_t, uintptr_t) __asm__("meh_stack_grow_more");
extern int check_stack_registers(void *, uintptr_t, uintptr_t, void *);
extern void darwin_move(void *, const void *, uintptr_t) __asm__("_meh_memmove_bytes");
extern void linux_move(void *, const void *, uintptr_t) __asm__("meh_memmove_bytes");

// The ABI test needs a successful commit, not real virtual-memory changes.
int darwin_commit(uintptr_t address, uintptr_t length, int protection) __asm__("_meh_mprotect");
int linux_commit(uintptr_t address, uintptr_t length, int protection) __asm__("meh_stack_commit_growth");
int darwin_commit(uintptr_t address, uintptr_t length, int protection) {
	return address != 0x1000 || length != 0x1000 || protection != 3;
}
int linux_commit(uintptr_t address, uintptr_t length, int protection) {
	return darwin_commit(address, length, protection);
}

int main(void) {
	uintptr_t context[24] = {0};
	void *implementations[] = {(void *)darwin_grow, (void *)linux_grow};
	void (*moves[])(void *, const void *, uintptr_t) = {darwin_move, linux_move};
	for (unsigned i = 0; i < 2; i++) {
		context[168 / 8] = 0x1000;
		context[184 / 8] = 0x2000;
		if (check_stack_registers(context, 0x1000, 0x1000, implementations[i]) ||
			context[184 / 8] != 0x1000) {
			fprintf(stderr, "%s stack growth corrupted registers or failed to grow\n", i ? "Linux" : "macOS");
			return 1;
		}
		for (unsigned direction = 0; direction < 2; direction++) {
			unsigned char actual[32], expected[32];
			for (unsigned j = 0; j < sizeof actual; j++) actual[j] = expected[j] = j;
			unsigned source = direction ? 5 : 2, destination = direction ? 2 : 5;
			memmove(expected + destination, expected + source, 7);
			moves[i](actual + destination, actual + source, 7);
			if (memcmp(actual, expected, sizeof actual)) {
				fprintf(stderr, "%s overlapping stack copy failed\n", i ? "Linux" : "macOS");
				return 1;
			}
		}
	}
	puts("ARM64 stack-growth register preservation and byte copying passed");
	return 0;
}

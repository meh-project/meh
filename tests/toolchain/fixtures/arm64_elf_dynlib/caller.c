#include "tickets.h"

extern bool raw_stack_check(int64_t, int64_t, int64_t, int64_t, int64_t, int64_t,
	int64_t, int64_t, bool, bool, int64_t) __asm__(RAW_STACK_SYMBOL);
extern int puts(const char *);

int main(void)
{
	if (!tickets_stackCheck(1, 2, 3, 4, 5, 6, 7, 8, true, false, 42)) return 1;
	if (tickets_stackCheck(1, 2, 3, 4, 5, 6, 7, 8, true, true, 42)) return 2;
	if (!raw_stack_check(1, 2, 3, 4, 5, 6, 7, 8, true, false, 42)) return 3;
	if (raw_stack_check(1, 2, 3, 4, 5, 6, 7, 8, true, true, 42)) return 4;
	void *ticket = tickets_newTicket(42);
	if (!ticket || tickets_consumeTicket(ticket) != 42 || tickets_deathCount() != 1) return 5;
	puts("ARM64 ELF C and raw Meh calls OK");
	return 42;
}

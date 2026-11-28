#include "tickets.h"

int _fltused;

extern void *CreateThread(void *, size_t, uint32_t (*)(void *), void *, uint32_t, void *);
extern uint32_t WaitForSingleObject(void *, uint32_t);
extern int32_t CloseHandle(void *);
extern void Sleep(uint32_t);

static int start;
static int results[2];

static uint32_t first_use(void *result)
{
	while (!__atomic_load_n(&start, __ATOMIC_ACQUIRE)) Sleep(0);
	tickets_large_result large = tickets_Large(1.25, 25, 3.5, 17);
	int passed = large.f0 == 42 && large.f1 == 2.25 && large.f2 == 3.5 && tickets_BootValue(1) == 73;
	__atomic_store_n((int *)result, passed, __ATOMIC_RELEASE);
	return 0;
}

int64_t check_dll(void)
{
	void *threads[] = {
		CreateThread(0, 0, first_use, &results[0], 0, 0),
		CreateThread(0, 0, first_use, &results[1], 0, 0),
	};
	__atomic_store_n(&start, 1, __ATOMIC_RELEASE);
	for (size_t i = 0; i < 2; i++) {
		if (!threads[i] || WaitForSingleObject(threads[i], 10000) != 0 ||
		    !__atomic_load_n(&results[i], __ATOMIC_ACQUIRE)) return 9;
		CloseHandle(threads[i]);
	}
	tickets_ClearBoot();
	tickets_flags_result flags = tickets_Flags(42);
	if (!flags.f0 || flags.f1) return 10;
	tickets_small_result small = tickets_Small(42);
	if (small.f0 != 43 || !small.f1 || small.f2 != -42) return 11;
	tickets_large_result large = tickets_Large(1.25, 25, 3.5, 17);
	if (large.f0 != 42 || large.f1 != 2.25 || large.f2 != 3.5) return 12;
	int64_t count = tickets_DeathCount();
	void *ticket = tickets_NewTicket(73);
	if (ticket == 0) return 13;
	if (tickets_ConsumeTicket(ticket) != 73 || tickets_DeathCount() != count + 1) return 14;
	return 73;
}

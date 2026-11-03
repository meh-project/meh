#include <stdint.h>
#include <stdio.h>

extern void initial_release_reset(void), initial_release_observe(uint64_t *, uint64_t *, uint64_t *);
extern uint64_t owner_reference_0(uint64_t, uint64_t, uint64_t, uint64_t *), owner_reference_1(uint64_t, uint64_t, uint64_t, uint64_t *), owner_reference_2(uint64_t, uint64_t, uint64_t, uint64_t *), owner_reference_3(uint64_t, uint64_t, uint64_t, uint64_t *);
struct owner_pair { uint64_t object, table; };
#define OWNER(n) extern struct owner_pair owner_interface_##n(uint64_t, uint64_t, uint64_t, uint64_t, uint64_t, uint64_t *)
OWNER(0); OWNER(1); OWNER(2); OWNER(3); OWNER(4); OWNER(5);
static uint64_t calls, old_object, old_callback, observed_flag;
static struct owner_pair installed;
static void (*release_watch)(uint64_t, uint64_t);
void owner_release_watch(void (*watch)(uint64_t, uint64_t)) { release_watch = watch; }
void owner_release_reset(void) { calls = 0; old_object = 0; old_callback = 0; release_watch = 0; }
void owner_release_observe(uint64_t *count, uint64_t *object, uint64_t *callback) { *count = calls; *object = old_object; *callback = old_callback; }
struct owner_pair owner_release(uint64_t, uint64_t, const struct owner_pair *, const uint64_t *) __asm__("_mehfn.release");
struct owner_pair owner_release(uint64_t object, uint64_t callback, const struct owner_pair *home, const uint64_t *flag)
{
	if (release_watch) { release_watch(object, callback); return (struct owner_pair){UINT64_MAX, UINT64_MAX}; }
	calls++; old_object = object; old_callback = callback; installed = *home; observed_flag = *flag;
	return (struct owner_pair){UINT64_C(0x0123456789abcdef), UINT64_C(0xfedcba9876543210)};
}

int check_local_owners(void)
{
	uint64_t values[] = {0, 1, UINT64_MAX};
	uint64_t (*refs[])(uint64_t, uint64_t, uint64_t, uint64_t *) = {owner_reference_0, owner_reference_1, owner_reference_2, owner_reference_3};
	for (unsigned mode = 0; mode < sizeof refs / sizeof *refs; mode++) {
		for (unsigned i = 0; i < sizeof values / sizeof *values; i++) {
			for (unsigned j = 0; j < sizeof values / sizeof *values; j++) {
				for (unsigned f = 0; f < sizeof values / sizeof *values; f++) {
					uint64_t count, old, value, flag_after = 123; initial_release_reset();
					uint64_t actual = refs[mode](values[i], values[j], values[f], &flag_after);
					initial_release_observe(&count, &old, &value);
					int borrowed = mode % 2; uint64_t expected_calls = !borrowed || values[f] != 0;
					if (actual != values[i] || count != expected_calls || flag_after != (borrowed ? 1 : values[f]) || (expected_calls && (old != values[j] || value != values[i]))) {
						fprintf(stderr, "reference owner mode %u input %u/%u/%u failed\n", mode, i, j, f); return 1;
					}
				}
			}
		}
	}
	struct owner_pair (*interfaces[])(uint64_t, uint64_t, uint64_t, uint64_t, uint64_t, uint64_t *) = {owner_interface_0, owner_interface_1, owner_interface_2, owner_interface_3, owner_interface_4, owner_interface_5};
	uint64_t callbacks[] = {0, 1, UINT64_MAX};
	for (unsigned mode = 0; mode < sizeof interfaces / sizeof *interfaces; mode++) {
		for (unsigned i = 0; i < sizeof values / sizeof *values; i++) {
			for (unsigned j = 0; j < sizeof values / sizeof *values; j++) {
				for (unsigned f = 0; f < sizeof values / sizeof *values; f++) {
					for (unsigned table = 0; table < 4; table++) {
						uint64_t previous_table = table == 0 ? 0 : (uint64_t)(uintptr_t)&callbacks[table - 1];
						if (values[j] == 0 && table == 1) previous_table = 1; /* The first nil guard must prevent dereferencing this address. */
						uint64_t flag_after = 123; calls = 0;
						struct owner_pair actual = interfaces[mode](values[i], values[(i + 1) % 3], values[j], previous_table, values[f], &flag_after);
						int borrowed = mode == 3 || mode == 5;
						uint64_t expected_calls = mode != 0 && (!borrowed || values[f] != 0) && values[j] != 0 && previous_table != 0;
						if (actual.object != values[i] || actual.table != values[(i + 1) % 3] || calls != expected_calls || flag_after != (borrowed ? 1 : values[f]) ||
							(expected_calls && (old_object != values[j] || old_callback != callbacks[table - 1] || installed.object != values[i] || installed.table != values[(i + 1) % 3] || observed_flag != (borrowed ? 1 : values[f])))) {
							fprintf(stderr, "interface owner mode %u input %u/%u/%u table %u failed\n", mode, i, j, f, table); return 1;
						}
					}
				}
			}
		}
	}
	return 0;
}

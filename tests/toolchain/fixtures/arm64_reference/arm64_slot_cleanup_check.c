#include <stdint.h>
#include <stdio.h>
#include <string.h>

extern void initial_release_reset(void), owner_release_reset(void);
extern void initial_release_watch(void (*)(uint64_t)), owner_release_watch(void (*)(uint64_t, uint64_t));
#define CLEANUP(n) extern void slot_cleanup_##n(uint64_t, uint64_t, uint64_t, uint64_t, uint64_t, uint64_t, uint64_t, uint64_t *)
CLEANUP(0); CLEANUP(1); CLEANUP(2); CLEANUP(3); CLEANUP(4); CLEANUP(5); CLEANUP(6); CLEANUP(7); CLEANUP(8); CLEANUP(9); CLEANUP(10); CLEANUP(11);
struct release_event { uint64_t kind, object, callback, home[7]; };
static struct release_event actual[4], expected[4];
static unsigned actual_count, expected_count;
static const uint64_t *active_home;
void cleanup_home(const uint64_t *home) { active_home = home; }
const uint64_t *cleanup_current_home(void) { return active_home; }
static void observe(uint64_t kind, uint64_t object, uint64_t callback)
{
	if (actual_count < 4) {
		struct release_event *event = &actual[actual_count];
		event->kind = kind; event->object = object; event->callback = callback;
		memcpy(event->home, active_home, sizeof event->home);
	}
	actual_count++;
}
static void observe_string(uint64_t object) { observe(1, object, 0); }
static void observe_class(uint64_t object, uint64_t callback) { observe(2, object, callback); }
static void expect(uint64_t kind, uint64_t object, uint64_t callback, const uint64_t *home)
{
	struct release_event *event = &expected[expected_count++];
	event->kind = kind; event->object = object; event->callback = callback;
	memcpy(event->home, home, sizeof event->home);
}
static void clear_string(uint64_t *home, unsigned at)
{
	uint64_t object = home[at]; home[at] = 0; expect(1, object, 0, home);
}
static void clear_interface(uint64_t *home, unsigned at)
{
	uint64_t object = home[at], table = home[at + 1]; home[at] = 0; home[at + 1] = 0;
	if (object && table) expect(2, object, *(const uint64_t *)(uintptr_t)table, home);
}
int check_slot_cleanup(void)
{
	void (*functions[])(uint64_t, uint64_t, uint64_t, uint64_t, uint64_t, uint64_t, uint64_t, uint64_t *) = {slot_cleanup_0, slot_cleanup_1, slot_cleanup_2, slot_cleanup_3, slot_cleanup_4, slot_cleanup_5, slot_cleanup_6, slot_cleanup_7, slot_cleanup_8, slot_cleanup_9, slot_cleanup_10, slot_cleanup_11};
	uint64_t values[] = {0, 1, UINT64_MAX, UINT64_C(0x8000000000000000)}, callbacks[] = {0, 1, UINT64_MAX};
	for (unsigned mode = 0; mode < sizeof functions / sizeof *functions; mode++) {
		for (unsigned v = 0; v < sizeof values / sizeof *values; v++) {
			for (unsigned f = 0; f < sizeof values / sizeof *values; f++) {
				for (unsigned table = 0; table < 4; table++) {
					uint64_t input[] = {values[v], values[(v + 1) % 4], 37, values[(v + 2) % 4], values[v], 59, values[f]}, output[7], after[7];
					unsigned interface_at = 6;
					if (mode == 5 || mode == 6) interface_at = 0;
					if (mode == 9 || mode == 10) interface_at = 4;
					if (mode == 11) interface_at = 3;
					if (interface_at < 6) {
						input[interface_at] = values[v]; input[interface_at + 1] = table ? (uint64_t)(uintptr_t)&callbacks[table - 1] : 0;
						if (!input[interface_at] && table == 1) input[interface_at + 1] = 1; /* Nil object must guard an invalid table. */
					}
					memcpy(after, input, sizeof after); memset(actual, 0, sizeof actual); memset(expected, 0, sizeof expected); actual_count = 0; expected_count = 0;
					int borrowed = mode == 4 || mode == 6 || mode == 8 || mode == 10;
					if (!borrowed || input[6]) {
						if (borrowed) after[6] = 0;
						if (mode >= 2 && mode <= 4) clear_string(after, 0);
						if (mode == 5 || mode == 6) clear_interface(after, 0);
						if (mode == 7 || mode == 8) {
							uint64_t first = after[0], second = after[1]; after[0] = 0; after[1] = 0;
							expect(1, first, 0, after); expect(1, second, 0, after);
						}
						if (mode == 9 || mode == 10) { clear_string(after, 1); clear_string(after, 3); clear_interface(after, 4); }
						if (mode == 11) { clear_string(after, 0); clear_string(after, 2); clear_interface(after, 3); }
					}
					initial_release_reset(); owner_release_reset(); initial_release_watch(observe_string); owner_release_watch(observe_class);
					functions[mode](input[0], input[1], input[2], input[3], input[4], input[5], input[6], output);
					initial_release_reset(); owner_release_reset();
					if (memcmp(output, after, sizeof after) || actual_count != expected_count || memcmp(actual, expected, sizeof actual)) {
						fprintf(stderr, "slot cleanup mode %u value %u flag %u table %u failed (calls %u/%u)\n", mode, v, f, table, actual_count, expected_count); return 1;
					}
				}
			}
		}
	}
	return 0;
}

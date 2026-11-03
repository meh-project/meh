#include <stdint.h>
#include <stdio.h>
#include <string.h>

extern const uint64_t *cleanup_current_home(void);
extern void initial_release_reset(void), initial_release_watch(void (*)(uint64_t));
#define SCOPE(n) extern void scope_cleanup_##n(uint64_t, uint64_t, uint64_t, uint64_t, uint64_t, uint64_t, uint64_t, uint64_t *)
SCOPE(0); SCOPE(1); SCOPE(2);
struct event { uint64_t kind, value, home[7]; };
static struct event actual[8], expected[8];
static unsigned actual_count, expected_count;
static void observe(uint64_t kind, uint64_t value)
{
	if (actual_count < 8) {
		struct event *event = &actual[actual_count]; event->kind = kind; event->value = value;
		memcpy(event->home, cleanup_current_home(), sizeof event->home);
	}
	actual_count++;
}
void scope_event(uint64_t marker) { observe(marker, 0); }
void scope_pop(void) __asm__("_mehfn.coroScopePop");
void scope_pop(void) { observe(30, 0); }
void scope_pop_to(uint64_t frame) __asm__("_mehfn.coroScopePopTo");
void scope_pop_to(uint64_t frame) { observe(40, frame); }
void scope_pool_end(uint64_t pool) __asm__("_mehfn.poolEnd");
void scope_pool_end(uint64_t pool) { observe(50, pool); }
static void observe_release(uint64_t object) { observe(60, object); }
static void expect(uint64_t kind, uint64_t value, const uint64_t *home)
{
	struct event *event = &expected[expected_count++]; event->kind = kind; event->value = value;
	memcpy(event->home, home, sizeof event->home);
}
int check_scope_cleanup(void)
{
	void (*functions[])(uint64_t, uint64_t, uint64_t, uint64_t, uint64_t, uint64_t, uint64_t, uint64_t *) = {scope_cleanup_0, scope_cleanup_1, scope_cleanup_2};
	uint64_t values[] = {0, 1, UINT64_MAX, UINT64_C(0x8000000000000000)};
	for (unsigned mode = 0; mode < sizeof functions / sizeof *functions; mode++) {
		for (unsigned v = 0; v < 4; v++) {
			for (unsigned a = 0; a < 4; a++) {
				for (unsigned b = 0; b < 4; b++) {
					for (unsigned h = 0; h < 4; h++) {
						uint64_t input[] = {values[v], values[(v + 1) % 4], values[a], values[b], values[(v + 2) % 4], values[(v + 3) % 4], values[h]}, after[7], output[7];
						memcpy(after, input, sizeof after); memset(actual, 0, sizeof actual); memset(expected, 0, sizeof expected); actual_count = 0; expected_count = 0;
						if (after[3]) { after[3] = 0; expect(22, 0, after); }
						if (after[2]) { after[2] = 0; expect(11, 0, after); }
						expect(30, 0, after); expect(40, after[5], after);
						uint64_t pool = after[4]; after[4] = 0; expect(50, pool, after);
						if (!after[6]) { uint64_t object = after[1]; after[1] = 0; expect(60, object, after); }
						uint64_t object = after[0]; after[0] = 0; expect(60, object, after);
						if (mode == 1) expect(30, 0, after);
						initial_release_reset(); initial_release_watch(observe_release);
						functions[mode](input[0], input[1], input[2], input[3], input[4], input[5], input[6], output);
						initial_release_reset();
						if (actual_count != expected_count || memcmp(actual, expected, sizeof actual) || memcmp(output, after, sizeof after)) {
							fprintf(stderr, "scope cleanup mode %u value %u flags %u/%u/%u failed (events %u/%u)\n", mode, v, a, b, h, actual_count, expected_count); return 1;
						}
					}
				}
			}
		}
	}
	return 0;
}

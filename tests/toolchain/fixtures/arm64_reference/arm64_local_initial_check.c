#include <stdint.h>
#include <stdio.h>
#include <string.h>

static uint64_t releases, released, installed;
static uint64_t released_first, installed_second;
static int pair_mode;
static const uint64_t *pair_home;
static void (*release_watch)(uint64_t);
void initial_release_watch(void (*watch)(uint64_t)) { release_watch = watch; }
void initial_release_reset(void) { releases = 0; released = 0; installed = 0; released_first = 0; installed_second = 0; pair_mode = 0; pair_home = 0; release_watch = 0; }
void initial_release_observe(uint64_t *count, uint64_t *old, uint64_t *value) { *count = releases; *old = released; *value = installed; }
void initial_release_pair_mode(void) { pair_mode = 1; }
void initial_release_pair_observe(uint64_t *first, uint64_t *second) { *first = released_first; *second = installed_second; }
struct release_clobber { uint64_t first, second; };
struct release_clobber local_release(uint64_t, uint64_t, const uint64_t *) __asm__("_mehfn.strRelease");
struct release_clobber local_release(uint64_t old, uint64_t unused, const uint64_t *home)
{
	(void)unused;
	if (release_watch) { release_watch(old); return (struct release_clobber){UINT64_MAX, UINT64_MAX}; }
	if (releases == 0) { released_first = old; if (pair_mode) pair_home = home; }
	if (pair_mode) home = pair_home;
	releases++; released = old; installed = *home; if (pair_mode) installed_second = home[1];
	return (struct release_clobber){old ^ UINT64_C(0x91726acfde80345b), UINT64_C(0xfedcba9876543210)};
}

extern uint64_t initial_store_0(uint64_t, uint64_t), initial_store_1(uint64_t, uint64_t), initial_store_2(uint64_t, uint64_t);
extern double initial_float_zero_0(void), initial_float_zero_1(void), initial_float_zero_31(void);
struct words { uint64_t first, second; };
extern struct words initial_zero_words_1(void), initial_zero_words_2(void);

int check_local_initial(void)
{
	uint64_t values[] = {0, 1, UINT64_MAX, UINT64_C(0x91726acfde80345b)};
	uint64_t (*stores[])(uint64_t, uint64_t) = {initial_store_0, initial_store_1, initial_store_2};
	for (unsigned mode = 0; mode < sizeof stores / sizeof *stores; mode++) {
		for (unsigned i = 0; i < sizeof values / sizeof *values; i++) {
			for (unsigned j = 0; j < sizeof values / sizeof *values; j++) {
				initial_release_reset();
				uint64_t actual = stores[mode](values[i], values[j]);
				if (actual != values[i] || releases != (mode > 0) || (mode > 0 && (released != values[j] || installed != values[i]))) {
					fprintf(stderr, "local store mode %u input %u/%u failed\n", mode, i, j); return 1;
				}
			}
		}
	}
	double (*floats[])(void) = {initial_float_zero_0, initial_float_zero_1, initial_float_zero_31};
	for (unsigned i = 0; i < sizeof floats / sizeof *floats; i++) {
		double actual = floats[i](); uint64_t bits; memcpy(&bits, &actual, sizeof bits);
		if (bits != 0) { fprintf(stderr, "floating initial zero %u failed\n", i); return 1; }
	}
	struct words first = initial_zero_words_1(), both = initial_zero_words_2();
	if (first.first != 0 || first.second != UINT64_MAX || both.first != 0 || both.second != 0) { fprintf(stderr, "zero local word count failed\n"); return 1; }
	return 0;
}

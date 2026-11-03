#include <stdint.h>
#include <stdio.h>
#include <string.h>

extern void lifetime_retain_watch(void (*)(uint64_t, uint64_t));
struct pair { uint64_t first, second; };
struct event { uint64_t kind, value; };
static struct event actual[2], expected[2];
static unsigned actual_count, expected_count;
static int bad_copy_context;
static void (*copy_watch)(uint64_t, uint64_t, uint64_t);
void ownership_copy_watch(void (*watch)(uint64_t, uint64_t, uint64_t)) { copy_watch = watch; }
static void observe(uint64_t kind, uint64_t value)
{
	if (actual_count < 2) actual[actual_count] = (struct event){kind, value};
	actual_count++;
}
struct pair copy_record(uint64_t) __asm__("_copy_owner_Record");
struct pair copy_record(uint64_t value) { observe(11, value); if (copy_watch) copy_watch(11, value, UINT64_MAX); return (struct pair){value ^ UINT64_C(0xa51c87603de294bf), UINT64_MAX}; }
struct pair copy_record_tsan(uint64_t, uint64_t) __asm__("_copy_owner_Record_tsan");
struct pair copy_record_tsan(uint64_t value, uint64_t context) { if (context) bad_copy_context = 1; observe(12, value); if (copy_watch) copy_watch(12, value, context); return (struct pair){value ^ UINT64_C(0xa51c87603de294bf), UINT64_MAX}; }
#define DECLARE(t, a, b) extern struct pair retain_pair_##t##_##a##_##b(uint64_t, uint64_t)
#define ROW(t, a) DECLARE(t,a,0); DECLARE(t,a,1); DECLARE(t,a,2); DECLARE(t,a,3); DECLARE(t,a,4); DECLARE(t,a,5); DECLARE(t,a,6)
#define MATRIX(t) ROW(t,0); ROW(t,1); ROW(t,2); ROW(t,3); ROW(t,4); ROW(t,5); ROW(t,6)
MATRIX(0); MATRIX(1);
#define FUNCTIONS(t,a) {retain_pair_##t##_##a##_0, retain_pair_##t##_##a##_1, retain_pair_##t##_##a##_2, retain_pair_##t##_##a##_3, retain_pair_##t##_##a##_4, retain_pair_##t##_##a##_5, retain_pair_##t##_##a##_6}
extern struct pair retain_interface(uint64_t, uint64_t);
static uint64_t secure(unsigned kind, unsigned tsan, uint64_t value)
{
	static const uint64_t kinds[] = {0, 7, 6, 8, 9, 10, 11};
	if (kind) expected[expected_count++] = (struct event){kinds[kind] + (kind == 6 && tsan), value};
	return kind == 6 ? value ^ UINT64_C(0xa51c87603de294bf) : value;
}
int check_ownership(void)
{
	struct pair (*functions[2][7][7])(uint64_t, uint64_t) = {
		{FUNCTIONS(0,0), FUNCTIONS(0,1), FUNCTIONS(0,2), FUNCTIONS(0,3), FUNCTIONS(0,4), FUNCTIONS(0,5), FUNCTIONS(0,6)},
		{FUNCTIONS(1,0), FUNCTIONS(1,1), FUNCTIONS(1,2), FUNCTIONS(1,3), FUNCTIONS(1,4), FUNCTIONS(1,5), FUNCTIONS(1,6)}
	};
	uint64_t values[] = {0, 1, UINT64_MAX, UINT64_C(0x8000000000000000)};
	lifetime_retain_watch(observe);
	for (unsigned tsan = 0; tsan < 2; tsan++) {
		for (unsigned first = 0; first < 7; first++) {
			for (unsigned second = 0; second < 7; second++) {
				for (unsigned i = 0; i < 4; i++) {
					for (unsigned j = 0; j < 4; j++) {
						memset(actual, 0, sizeof actual); memset(expected, 0, sizeof expected); actual_count = 0; expected_count = 0; bad_copy_context = 0;
						uint64_t wanted_first = secure(first, tsan, values[i]);
						uint64_t wanted_second = secure(second, tsan, values[j]);
						struct pair wanted = {wanted_first, wanted_second};
						struct pair result = functions[tsan][first][second](values[i], values[j]);
						if (memcmp(&result, &wanted, sizeof result) || actual_count != expected_count || memcmp(actual, expected, sizeof actual) || bad_copy_context) {
							fprintf(stderr, "pair retain/copy %u/%u instrumented %u input %u/%u failed\n", first, second, tsan, i, j); return 1;
						}
					}
				}
			}
		}
	}
	for (unsigned i = 0; i < 4; i++) {
		for (unsigned j = 0; j < 4; j++) {
			actual_count = 0; struct pair result = retain_interface(values[i], values[j]);
			if (result.first != values[i] || result.second != values[j] || actual_count != 1 || actual[0].kind != 6 || actual[0].value != values[i]) { fprintf(stderr, "interface retain input %u/%u failed\n", i, j); return 1; }
		}
	}
	lifetime_retain_watch(0);
	return 0;
}

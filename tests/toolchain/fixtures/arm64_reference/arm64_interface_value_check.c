#include <stdint.h>
#include <stdio.h>

struct interface_pair { uint64_t object, table; };
extern struct interface_pair interface_nil(void);
extern struct interface_pair interface_local_false(uint64_t, uint64_t), interface_local_true(uint64_t, uint64_t);
#define CALL(n) extern struct interface_pair interface_call_##n(uint64_t,uint64_t)
CALL(0); CALL(1); CALL(2); CALL(3); CALL(4); CALL(5);
extern struct interface_pair interface_field(const uint64_t *);
extern struct interface_pair interface_class_0(uint64_t), interface_class_1(uint64_t);
extern struct interface_pair interface_function_0(void), interface_function_1(void);
extern void lifetime_retain_watch(void (*)(uint64_t,uint64_t));

const uint64_t interface_class_table[] __asm__("_meh.itab.I.C") = { UINT64_C(0x173928ab) };
const uint64_t interface_function_table[] __asm__("_meh.itab.I.Closure") = { UINT64_C(0x173928ac) };
static uint64_t allocation[4], allocation_count, allocation_size;
static uint64_t retain_count, retained_value, retained_kind;
void *interface_allocate(uint64_t size) __asm__("_mehfn.classAlloc");
void *interface_allocate(uint64_t size)
{
	allocation_count++; allocation_size = size;
	return allocation;
}
static void observe_retain(uint64_t kind, uint64_t value)
{
	retain_count++; retained_kind = kind; retained_value = value;
}
int check_interface_values(void)
{
	struct interface_pair nil = interface_nil();
	if (nil.object || nil.table) { fputs("nil interface failed\n", stderr); return 1; }
	uint64_t values[] = { 0, 1, UINT64_MAX, UINT64_C(0x8000000000000000), UINT64_C(0x1739abef9682cd45) };
	struct interface_pair (*pairs[])(uint64_t,uint64_t) = { interface_local_false, interface_local_true, interface_call_0, interface_call_1, interface_call_2, interface_call_3, interface_call_4, interface_call_5 };
	for (unsigned mode = 0; mode < sizeof pairs / sizeof pairs[0]; mode++)
		for (unsigned a = 0; a < sizeof values / sizeof values[0]; a++)
			for (unsigned b = 0; b < sizeof values / sizeof values[0]; b++) {
				struct interface_pair pair = pairs[mode](values[a], values[b]);
				uint64_t field[] = { 37, values[a], values[b], 41 };
				struct interface_pair loaded = interface_field(field);
				if (pair.object != values[a] || pair.table != values[b] || loaded.object != values[a] || loaded.table != values[b]) {
					fprintf(stderr, "interface pair/field %u %u/%u failed\n", mode, a, b); return 1;
				}
			}
	lifetime_retain_watch(observe_retain);
	struct interface_pair (*classes[])(uint64_t) = { interface_class_0, interface_class_1 };
	for (unsigned owned = 0; owned < 2; owned++)
		for (unsigned a = 0; a < sizeof values / sizeof values[0]; a++) {
			retain_count = retained_kind = retained_value = 0;
			struct interface_pair pair = classes[owned](values[a]);
			if (pair.object != values[a] || pair.table != (uintptr_t)interface_class_table || retain_count != 1 - owned ||
				(!owned && (retained_kind != 6 || retained_value != values[a]))) {
				fprintf(stderr, "class interface %u input %u failed\n", owned, a); return 1;
			}
		}
	lifetime_retain_watch(0);
	struct interface_pair (*functions[])(void) = { interface_function_0, interface_function_1 };
	for (unsigned mode = 0; mode < 2; mode++) {
		allocation_count = allocation_size = 0;
		struct interface_pair pair = functions[mode]();
		if (pair.object != (uintptr_t)allocation || pair.table != (uintptr_t)interface_function_table || allocation_count != 1 || allocation_size != sizeof allocation) {
			fprintf(stderr, "function interface %u failed\n", mode); return 1;
		}
	}
	return 0;
}

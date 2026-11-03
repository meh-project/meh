#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <stdlib.h>

typedef void (*destructor)(void *);
#define DECL(n) extern void dealloc_alias_##n(void *)
DECL(0); DECL(1); DECL(2); DECL(3); DECL(4); DECL(5); DECL(6); DECL(7); DECL(8); DECL(9); DECL(10); DECL(11);
extern void dealloc_alias_1_extra(void *);
static unsigned char storage[32768];
static unsigned events[32], event_count;
static unsigned current;
static size_t weak_offset;
static void fail(const char *message) { fprintf(stderr, "destructor %u: %s\n", current, message); exit(1); }
static void clobber(void)
{
	__asm__ volatile("mov x9, #9\nmov x10, #10\nmov x11, #11\nmov x12, #12\nmov x13, #13\nmov x14, #14\nmov x15, #15\nmov x16, #16\nmov x17, #17"
		: : : "x9", "x10", "x11", "x12", "x13", "x14", "x15", "x16", "x17", "memory");
}
static void event(unsigned kind) { if (event_count >= 32) fail("event overflow"); events[event_count++] = kind; }
static void value(uintptr_t actual, uintptr_t expected) { if (actual != expected) fail("incorrect cleanup operand"); }
void dealloc_deinit(void *p)
{
	value((uintptr_t)p, (uintptr_t)storage);
	if (current == 1) {
		uint32_t count, canary; memcpy(&count, p, 4); memcpy(&canary, (unsigned char *)p + 4, 4);
		if (count != UINT32_C(0x7fffffff) || canary != UINT32_C(0xaabbccdd)) fail("immortal teardown counter or neighbouring bytes changed");
	}
	event(1); clobber();
}
void dealloc_weak_clear(void *p) { value((uintptr_t)p, (uintptr_t)storage + weak_offset); memset(p, 0, 8); event(2); clobber(); }
void dealloc_string(uintptr_t p)
{
	value(p, 101);
	size_t offset = 0;
	if (current == 1) offset = event_count == 2 ? 24 : event_count == 7 ? 72 : 96;
	else if (current == 6) offset = 5;
	else if (current == 8) offset = 32760;
	else if (current == 10) offset = 32752;
	uint64_t remaining; memcpy(&remaining, storage + offset, 8); value(remaining, 0);
	event(3); clobber();
}
void dealloc_collection(uintptr_t p) { value(p, 102); event(4); clobber(); }
void dealloc_class(uintptr_t p) { value(p, 103); event(5); clobber(); }
void dealloc_record(uintptr_t p) { value(p, 104); event(6); clobber(); }
void dealloc_interface(uintptr_t p, uintptr_t table)
{
	value(p, 105); value(table, 106);
	size_t offset = current == 1 ? 56 : current == 3 ? 8 : 12;
	uint64_t data, dispatch; memcpy(&data, storage + offset, 8); memcpy(&dispatch, storage + offset + 8, 8);
	value(data, 0); value(dispatch, 0); event(7); clobber();
}
void dealloc_pair(uintptr_t a, uintptr_t b) { value(a, 107); value(b, 108); event(8); clobber(); }
void dealloc_wide(uintptr_t p) { value(p, 109); event(9); clobber(); }
void dealloc_weak_nil(void *p) { value((uintptr_t)p, (uintptr_t)storage); event(10); clobber(); }
void dealloc_raw_free(void *p) { value((uintptr_t)p, (uintptr_t)storage); event(11); clobber(); }
static void word(size_t offset, uint64_t bits) { memcpy(storage + offset, &bits, 8); }
static void run(destructor destroy, const unsigned *expected, size_t count)
{
	event_count = 0; destroy(storage);
	if (event_count != count || memcmp(events, expected, count * sizeof *expected)) fail("cleanup order changed");
}
int check_dealloc_helpers(void)
{
	static destructor functions[] = {dealloc_alias_0, dealloc_alias_1, dealloc_alias_2, dealloc_alias_3, dealloc_alias_4, dealloc_alias_5,
		dealloc_alias_6, dealloc_alias_7, dealloc_alias_8, dealloc_alias_9, dealloc_alias_10, dealloc_alias_11};
	static const unsigned class_empty[] = {10, 11}, record_empty[] = {11};
	static const unsigned mixed[] = {1, 2, 3, 4, 5, 6, 7, 3, 5, 3, 5, 10, 11};
	static const unsigned record[] = {3, 7, 11}, record_deinit[] = {1, 3, 11};
	static const unsigned string[] = {3, 11}, weak[] = {2, 10, 11}, pair[] = {3, 5, 11};
	for (current = 0; current < 12; current++) {
		memset(storage, 0, sizeof storage); word(0, 5); weak_offset = 0;
		if (current == 1) {
			word(0, UINT64_C(0xaabbccdd00000005)); weak_offset = 16;
			word(24, 101); word(32, 102); word(40, 103); word(48, 104); word(56, 105); word(64, 106); word(72, 101); word(80, 103); word(96, 101); word(104, 103);
			run(functions[current], mixed, sizeof mixed / sizeof *mixed);
			word(0, UINT64_C(0xaabbccdd00000005));
			word(24, 101); word(32, 102); word(40, 103); word(48, 104); word(56, 105); word(64, 106); word(72, 101); word(80, 103); word(96, 101); word(104, 103);
			run(dealloc_alias_1_extra, mixed, sizeof mixed / sizeof *mixed);
			destructor volatile first = functions[current], second = dealloc_alias_1_extra;
			if (first != second) fail("alias entries have different addresses");
		} else if (current == 0 || current == 11) run(functions[current], class_empty, 2);
		else if (current == 3) { word(0, 101); word(8, 105); word(16, 106); run(functions[current], record, 3); }
		else if (current == 4) { word(0, 101); run(functions[current], record_deinit, 3); }
		else if (current == 6) {
			static const unsigned with_string[] = {3, 5, 11}, with_interface[] = {4, 7, 11};
			for (uint32_t tag = 0; tag <= 4; tag++) {
				memset(storage, 0, 64); memcpy(storage, &tag, 4);
				if (tag == 1) { storage[4] = 1; word(5, 101); word(13, 103); run(functions[current], with_string, 3); }
				else if (tag == 2) { word(4, 102); word(12, 105); word(20, 106); run(functions[current], with_interface, 3); }
				else run(functions[current], record_empty, 1);
			}
		} else if (current == 8) { word(32760, 101); run(functions[current], string, 2); }
		else if (current == 9) { weak_offset = 4096; run(functions[current], weak, 3); }
		else if (current == 10) { word(32752, 101); word(32760, 103); run(functions[current], pair, 3); }
		else run(functions[current], record_empty, 1);
		if (current != 0 && current != 1 && current != 9 && current != 11) {
			event_count = 0; functions[current](NULL); if (event_count) fail("nil record/variant invoked cleanup");
		}
	}
	return 0;
}

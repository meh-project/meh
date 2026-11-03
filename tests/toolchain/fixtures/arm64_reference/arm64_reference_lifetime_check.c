#include <stdint.h>
#include <stdio.h>

extern void owner_release_reset(void), owner_release_observe(uint64_t *, uint64_t *, uint64_t *);
static uint64_t calls, recorded_kind, recorded_object, recorded_callback;
static void (*retain_watch)(uint64_t, uint64_t);
static void (*call_watch)(uint64_t, uint64_t, uint64_t);
void lifetime_call_watch(void (*watch)(uint64_t, uint64_t, uint64_t)) { call_watch = watch; }
void lifetime_retain_watch(void (*watch)(uint64_t, uint64_t)) { retain_watch = watch; }
static uint64_t record(uint64_t kind, uint64_t object, uint64_t callback)
{
	calls++; recorded_kind = kind; recorded_object = object; recorded_callback = callback;
	if (call_watch) call_watch(kind, object, callback);
	return object ^ UINT64_C(0x70615243fdecba98);
}
#define SIMPLE(name, symbol, kind) uint64_t name(uint64_t) __asm__(symbol); uint64_t name(uint64_t object) { return record(kind, object, 0); }
SIMPLE(dealloc_class, "_release_family_dealloc_Class", 14)
SIMPLE(dealloc_record, "_release_family_dealloc_Record", 1)
SIMPLE(callback_nested, "_release_family_callback_Nested", 15)
SIMPLE(release_set, "_mehfn.setRelease", 2)
SIMPLE(release_map, "_mehfn.mapRelease", 3)
SIMPLE(release_bytes, "_mehfn.bytesRelease", 4)
struct retain_clobber { uint64_t first, second; };
#define RETAIN_CLOBBER(name, symbol, kind) struct retain_clobber name(uint64_t) __asm__(symbol); struct retain_clobber name(uint64_t object) { uint64_t poisoned = record(kind, object, 0); if (retain_watch) retain_watch(kind, object); return (struct retain_clobber){poisoned, UINT64_MAX}; }
RETAIN_CLOBBER(retain_class, "_mehfn.retain", 6)
RETAIN_CLOBBER(retain_string, "_mehfn.strRetain", 7)
RETAIN_CLOBBER(retain_list, "_mehfn.listRetain", 8)
RETAIN_CLOBBER(retain_map, "_mehfn.mapRetain", 9)
RETAIN_CLOBBER(retain_set, "_mehfn.setRetain", 10)
uint64_t release_list(uint64_t, uint64_t) __asm__("_mehfn.listRelease");
uint64_t release_list(uint64_t object, uint64_t callback) { return record(5, object, callback); }
extern void string_release_address(uint64_t) __asm__("_mehfn.strRelease");

#define RELEASE(n) extern void release_family_##n(uint64_t, uint64_t, const uint64_t *, const uint64_t *)
RELEASE(0); RELEASE(1); RELEASE(2); RELEASE(3); RELEASE(4); RELEASE(5); RELEASE(6); RELEASE(7); RELEASE(8); RELEASE(9); RELEASE(10); RELEASE(11); RELEASE(12); RELEASE(13);
#define RETAIN(n) extern uint64_t retain_family_##n(uint64_t)
RETAIN(0); RETAIN(1); RETAIN(2); RETAIN(3); RETAIN(4);
#define ADDRESS(n) extern uint64_t lifetime_address_##n##_0(void), lifetime_address_##n##_1(void)
ADDRESS(0); ADDRESS(1); ADDRESS(30);

int check_reference_lifetimes(void)
{
	void (*release[])(uint64_t, uint64_t, const uint64_t *, const uint64_t *) = {release_family_0, release_family_1, release_family_2, release_family_3, release_family_4, release_family_5, release_family_6, release_family_7, release_family_8, release_family_9, release_family_10, release_family_11, release_family_12, release_family_13};
	uint64_t values[] = {0, 1, UINT64_MAX, UINT64_C(0x8000000000000000)};
	for (unsigned mode = 0; mode < sizeof release / sizeof *release; mode++) {
		for (unsigned i = 0; i < sizeof values / sizeof *values; i++) {
			uint64_t home[] = {17, 29}, flag = 7, owner_count, owner_object, owner_callback;
			calls = 0; recorded_kind = 0; recorded_object = 0; recorded_callback = 0; owner_release_reset();
			release[mode](values[i], UINT64_MAX, home, &flag);
			owner_release_observe(&owner_count, &owner_object, &owner_callback);
			if (mode == 0) {
				if (owner_count != 1 || owner_object != values[i] || owner_callback != (uint64_t)(uintptr_t)&dealloc_class || calls != 0) { fprintf(stderr, "class release input %u failed\n", i); return 1; }
			} else {
				uint64_t expected_callback = 0, expected_kind = mode < 5 ? mode : 5;
				if (mode == 6 || mode == 7) expected_callback = (uint64_t)(uintptr_t)&string_release_address;
				if (mode >= 8) expected_callback = (uint64_t)(uintptr_t)&callback_nested;
				if (calls != 1 || recorded_kind != expected_kind || recorded_object != values[i] || recorded_callback != expected_callback || owner_count != 0) { fprintf(stderr, "release family mode %u input %u failed\n", mode, i); return 1; }
			}
		}
	}
	uint64_t (*retain[])(uint64_t) = {retain_family_0, retain_family_1, retain_family_2, retain_family_3, retain_family_4};
	for (unsigned mode = 0; mode < sizeof retain / sizeof *retain; mode++) {
		for (unsigned i = 0; i < sizeof values / sizeof *values; i++) {
			calls = 0; uint64_t actual = retain[mode](values[i]);
			if (actual != values[i] || calls != 1 || recorded_kind != mode + 6 || recorded_object != values[i]) { fprintf(stderr, "retain family mode %u input %u failed\n", mode, i); return 1; }
		}
	}
	uint64_t (*address[])(void) = {lifetime_address_0_0, lifetime_address_0_1, lifetime_address_1_0, lifetime_address_1_1, lifetime_address_30_0, lifetime_address_30_1};
	for (unsigned i = 0; i < sizeof address / sizeof *address; i++) {
		calls = 0; uint64_t actual = address[i]();
		if (actual != (uint64_t)(uintptr_t)&dealloc_class || calls != 0) { fprintf(stderr, "function address case %u failed\n", i); return 1; }
	}
	return 0;
}

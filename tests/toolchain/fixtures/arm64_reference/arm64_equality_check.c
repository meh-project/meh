#include <stdint.h>
#include <stdio.h>
#include <string.h>

typedef uint64_t (*comparison)(const void *, const void *);
#define UNION(n) extern uint64_t equal_union_##n(const void *, const void *)
UNION(1); UNION(2); UNION(4); UNION(8); UNION(16); UNION(24); UNION(32768);
#define RECORD(n) extern uint64_t equal_record_##n(const void *, const void *)
RECORD(0); RECORD(1); RECORD(2); RECORD(3);
extern uint64_t equal_scalar_variant(const void *, const void *);
extern uint64_t equal_managed_variant(const void *, const void *);
extern uint64_t equal_variant_tags(const void *, const void *);
static unsigned string_calls;
int equal_stringcmp(const char *a, const char *b) { string_calls++; return strcmp(a, b); }
uint64_t equal_nested_record(const uint64_t *a, const uint64_t *b) { return *a == *b; }
static void word(void *data, size_t offset, uint64_t bits) { memcpy((unsigned char *)data + offset, &bits, 8); }
static void tag(void *data, uint32_t value) { memcpy(data, &value, 4); }
static int expect(comparison compare, const void *a, const void *b, uint64_t value, const char *name)
{
	uint64_t actual = compare(a, b);
	if (actual != value) { fprintf(stderr, "equality %s: got %llu, expected %llu\n", name, (unsigned long long)actual, (unsigned long long)value); return 1; }
	return 0;
}
int check_equality_helpers(void)
{
	unsigned char a[32768] = {0}, b[32768] = {0};
	static const struct { size_t size; comparison compare; } unions[] = {
		{1, equal_union_1}, {2, equal_union_2}, {4, equal_union_4}, {8, equal_union_8},
		{16, equal_union_16}, {24, equal_union_24}, {32768, equal_union_32768}
	};
	for (size_t index = 0; index < sizeof unions / sizeof *unions; index++) {
		size_t size = unions[index].size;
		memset(a, 0, sizeof a); memset(b, 0, sizeof b);
		if (expect(unions[index].compare, a, b, 1, "union equal")) return 1;
		for (size_t byte = 0; byte < size; byte++) {
			b[byte] = 0x80;
			if (expect(unions[index].compare, a, b, 0, "union changed byte")) return 1;
			b[byte] = 0;
		}
		if (size < 8) { b[size] = 1; if (expect(unions[index].compare, a, b, 1, "union ignored upper bytes")) return 1; }
	}
	word(a, 0, UINT64_C(0x7ff8000000000123)); word(b, 0, UINT64_C(0x7ff8000000000123));
	if (expect(equal_union_8, a, b, 1, "union matching NaN payload")) return 1;
	word(b, 0, UINT64_C(0x7ff8000000000124));
	if (expect(equal_union_8, a, b, 0, "union distinct NaN payload")) return 1;
	word(a, 0, 0); word(b, 0, UINT64_C(0x8000000000000000));
	if (expect(equal_union_8, a, b, 0, "union signed zero")) return 1;
	if (expect(equal_record_0, NULL, NULL, 1, "empty record")) return 1;
	uint64_t inner_a = 37, inner_b = 37;
	const char text_a[] = "same", text_b[] = "same";
	memset(a, 0, sizeof a); memset(b, 0, sizeof b);
	a[0] = b[0] = 1; a[1] = b[1] = 255;
	word(a, 8, UINT64_MAX); word(b, 8, UINT64_MAX);
	word(a, 16, 0); word(b, 16, UINT64_C(0x8000000000000000));
	word(a, 24, (uintptr_t)text_a); word(b, 24, (uintptr_t)text_b);
	word(a, 32, (uintptr_t)&inner_a); word(b, 32, (uintptr_t)&inner_b);
	word(a, 40, 123); word(b, 40, 123); word(a, 48, 1); word(b, 48, 2);
	if (expect(equal_record_1, a, b, 1, "mixed record with string content, nested value and interface data identity")) return 1;
	const size_t fields[] = {0, 1, 2, 4, 8, 40};
	for (size_t i = 0; i < sizeof fields / sizeof *fields; i++) {
		b[fields[i]] ^= 1;
		if (expect(equal_record_1, a, b, 0, "record field changed")) return 1;
		b[fields[i]] ^= 1;
	}
	inner_b++;
	if (expect(equal_record_1, a, b, 0, "nested record changed")) return 1;
	inner_b--;
	word(a, 16, UINT64_C(0x7ff8000000000001)); word(b, 16, UINT64_C(0x7ff8000000000001));
	if (expect(equal_record_1, a, b, 0, "record NaN is unequal")) return 1;
	word(a, 0, 0); word(b, 0, UINT64_C(0x8000000000000000));
	if (expect(equal_record_2, a, b, 1, "normalised float32 signed zero")) return 1;
	word(a, 32760, 91); word(b, 32760, 91);
	if (expect(equal_record_3, a, b, 1, "last scaled record offset")) return 1;
	word(b, 32760, 92);
	if (expect(equal_record_3, a, b, 0, "last scaled record offset differs")) return 1;
	memset(a, 0, 128); memset(b, 0, 128);
	for (uint32_t value = 0; value <= 257; value++) {
		tag(a, value); tag(b, value);
		if (expect(equal_variant_tags, a, b, value <= 256, "tag boundary and unknown tag")) return 1;
	}
	for (uint32_t value = 0; value < 6; value++) {
		memset(a, 0, 128); memset(b, 0, 128); tag(a, value); tag(b, value);
		if (expect(equal_scalar_variant, a, b, 1, "scalar active case")) return 1;
		if (value) { b[4] = 1; if (expect(equal_scalar_variant, a, b, 0, "scalar changed payload")) return 1; }
	}
	for (uint32_t value = 3; value <= 4; value++) {
		tag(a, value); tag(b, value); word(a, 4, 0); word(b, 4, UINT64_C(0x8000000000000000));
		if (expect(equal_scalar_variant, a, b, 1, "variant floating signed zero")) return 1;
		word(a, 4, UINT64_C(0x7ff8000000000001)); word(b, 4, UINT64_C(0x7ff8000000000001));
		if (expect(equal_scalar_variant, a, b, 0, "variant NaN is unequal")) return 1;
	}
	for (uint32_t value = 0; value < 6; value++) {
		memset(a, 0, 128); memset(b, 0, 128); tag(a, value); tag(b, value);
		if (value == 1 || value == 2) { word(a, 4, (uintptr_t)text_a); word(b, 4, (uintptr_t)text_b); }
		if (value == 3) { word(a, 4, 9); word(b, 4, 9); word(a, 12, 1); word(b, 12, 2); }
		if (value == 4) { word(a, 12, (uintptr_t)text_a); word(b, 12, (uintptr_t)text_b); }
		if (value == 5) { word(a, 5, (uintptr_t)text_a); word(b, 5, (uintptr_t)text_b); }
		if (expect(equal_managed_variant, a, b, 1, "managed active packed payload")) return 1;
		unsigned before = string_calls; tag(b, value + 1);
		if (expect(equal_managed_variant, a, b, 0, "managed tag differs") || string_calls != before) return 1;
	}
	tag(a, 99); tag(b, 99); unsigned before = string_calls;
	if (expect(equal_managed_variant, a, b, 0, "managed unknown tag") || string_calls != before) return 1;
	return 0;
}

#include <stdint.h>
#include <stdio.h>
#include <string.h>

#define DECLARE(n) extern double literal_float_##n##_0(void), literal_float_##n##_1(void), literal_float_##n##_31(void)
DECLARE(0); DECLARE(1); DECLARE(2); DECLARE(3); DECLARE(4); DECLARE(5); DECLARE(6);
DECLARE(7); DECLARE(8); DECLARE(9); DECLARE(10); DECLARE(11); DECLARE(12); DECLARE(13);
struct meh_string { uint64_t refs; const unsigned char *data; uint64_t capacity, length; };
#define STRING(n) extern const struct meh_string *literal_string_##n(void)
STRING(0); STRING(1); STRING(2); STRING(3); STRING(4); STRING(5); STRING(6);
#define BOOLEAN(n) extern uint64_t literal_bool_##n(void)
BOOLEAN(0); BOOLEAN(1); BOOLEAN(2); BOOLEAN(3); BOOLEAN(4); BOOLEAN(5);

int check_literals(void)
{
	struct { uint64_t bits; double (*run[3])(void); } floating[] = {
#define CASE(n, bits) {UINT64_C(bits), {literal_float_##n##_0, literal_float_##n##_1, literal_float_##n##_31}}
		CASE(0, 0), CASE(1, 0x3fe0000000000000), CASE(2, 0x3ff0000000000000), CASE(3, 0x4000000000000000),
		CASE(4, 0), CASE(5, 0x3fe0000000000000), CASE(6, 0x400921fb54442d18), CASE(7, 1),
		CASE(8, 0x0010000000000000), CASE(9, 0x7fefffffffffffff), CASE(10, 0x7ff0000000000000), CASE(11, 0),
		CASE(12, 0x8000000000000000), CASE(13, 0x3ff0000000000001)
	};
	for (size_t i = 0; i < sizeof floating / sizeof *floating; i++) {
		for (size_t j = 0; j < 3; j++) {
			double value = floating[i].run[j](); uint64_t bits; memcpy(&bits, &value, sizeof bits);
			if (bits != floating[i].bits) { fprintf(stderr, "literal FP case %zu register %zu failed\n", i, j); return 1; }
		}
	}
	struct { const struct meh_string *(*run)(void); const char *bytes; size_t length; } strings[] = {
		{literal_string_0, "", 0}, {literal_string_1, "a\0b", 3}, {literal_string_2, "Blåbær 🍓", 13},
		{literal_string_3, "line\nquote\"slash\\", 17}, {literal_string_4, "repeat", 6},
		{literal_string_5, "repeat", 6}, {literal_string_6, "", 0}
	};
	for (size_t i = 0; i < sizeof strings / sizeof *strings; i++) {
		const struct meh_string *value = strings[i].run();
		if (value->refs != INT32_MAX || value->capacity != strings[i].length + 1 || value->length != strings[i].length ||
			memcmp(value->data, strings[i].bytes, strings[i].length) || value->data[strings[i].length]) {
			fprintf(stderr, "literal string header/bytes case %zu failed\n", i); return 1;
		}
	}
	if (literal_string_4() != literal_string_5() || literal_string_0() != literal_string_6()) return 1;
	uint64_t (*booleans[])(void) = {literal_bool_0, literal_bool_1, literal_bool_2, literal_bool_3, literal_bool_4, literal_bool_5};
	for (size_t i = 0; i < sizeof booleans / sizeof *booleans; i++) {
		if (booleans[i]() != (i != 0)) { fprintf(stderr, "literal Boolean case %zu failed\n", i); return 1; }
	}
	return 0;
}

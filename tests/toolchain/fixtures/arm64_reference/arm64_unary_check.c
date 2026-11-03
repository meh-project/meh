#include <inttypes.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

#define DECL(name) extern uint64_t unary_neg_##name(uint64_t); extern uint64_t unary_not_##name(uint64_t);
DECL(i8) DECL(i16) DECL(i32) DECL(i64) DECL(u8) DECL(u16) DECL(u32) DECL(u64)
extern uint64_t unary_bool(uint64_t);
extern double unary_f32(double), unary_f64(double);

int check_unary(void)
{
	static const struct {
		unsigned width; int signed_value;
		uint64_t (*negate)(uint64_t), (*complement)(uint64_t);
	} cases[] = {
		{8, 1, unary_neg_i8, unary_not_i8}, {16, 1, unary_neg_i16, unary_not_i16},
		{32, 1, unary_neg_i32, unary_not_i32}, {64, 1, unary_neg_i64, unary_not_i64},
		{8, 0, unary_neg_u8, unary_not_u8}, {16, 0, unary_neg_u16, unary_not_u16},
		{32, 0, unary_neg_u32, unary_not_u32}, {64, 0, unary_neg_u64, unary_not_u64}
	};
	uint64_t values[] = {0, 1, 2, 127, 128, 255, 256, 32767, 32768, 65535, 65536,
		UINT32_MAX, UINT64_C(0x80000000), INT64_MAX, UINT64_C(0x8000000000000000),
		UINT64_MAX, UINT64_MAX - 1, UINT64_C(0xaaaaaaaaaaaaaaaa), UINT64_C(0x5555555555555555)};
	for (size_t i = 0; i < sizeof values / sizeof *values; i++) {
		if (unary_bool(values[i]) != (values[i] == 0)) return 1;
		for (size_t j = 0; j < sizeof cases / sizeof *cases; j++) {
			uint64_t value = values[i]; unsigned width = cases[j].width;
			if (width < 64) {
				uint64_t mask = (UINT64_C(1) << width) - 1; value &= mask;
				if (cases[j].signed_value && (value & (UINT64_C(1) << (width - 1)))) value |= ~mask;
			}
			/* The consumer, rather than the unary operation, narrows the result. */
			if (cases[j].negate(value) != 0 - value || cases[j].complement(value) != ~value) {
				fprintf(stderr, "unary case %zu input=%016" PRIx64 " failed\n", j, value); return 1;
			}
		}
	}
	uint64_t floats[] = {0, UINT64_C(0x8000000000000000), 1, UINT64_C(0x8000000000000001),
		UINT64_C(0x3ff0000000000000), UINT64_C(0xbff0000000000000),
		UINT64_C(0x7fefffffffffffff), UINT64_C(0xffefffffffffffff),
		UINT64_C(0x7ff0000000000000), UINT64_C(0xfff0000000000000),
		UINT64_C(0x7ff8000000000042), UINT64_C(0xfff8000000000042),
		UINT64_C(0x7ff0000000000042), UINT64_C(0xfff0000000000042)};
	double (*functions[])(double) = {unary_f32, unary_f64};
	for (size_t i = 0; i < sizeof floats / sizeof *floats; i++) {
		for (size_t j = 0; j < sizeof functions / sizeof *functions; j++) {
			double value, result; uint64_t actual;
			memcpy(&value, &floats[i], sizeof value); result = functions[j](value); memcpy(&actual, &result, sizeof actual);
			if (actual != (floats[i] ^ UINT64_C(0x8000000000000000))) {
				fprintf(stderr, "floating unary case %zu input=%016" PRIx64 " failed\n", j, floats[i]); return 1;
			}
		}
	}
	return 0;
}

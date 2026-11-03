#include <inttypes.h>
#include <math.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>

#define INT_TARGETS(s) \
	extern uint64_t cast_##s##_i8(uint64_t); extern uint64_t cast_##s##_i16(uint64_t); \
	extern uint64_t cast_##s##_i32(uint64_t); extern uint64_t cast_##s##_i64(uint64_t); \
	extern uint64_t cast_##s##_u8(uint64_t); extern uint64_t cast_##s##_u16(uint64_t); \
	extern uint64_t cast_##s##_u32(uint64_t); extern uint64_t cast_##s##_u64(uint64_t); \
	extern double cast_##s##_f32(uint64_t); extern double cast_##s##_f64(uint64_t)
INT_TARGETS(i8); INT_TARGETS(i16); INT_TARGETS(i32); INT_TARGETS(i64);
INT_TARGETS(u8); INT_TARGETS(u16); INT_TARGETS(u32); INT_TARGETS(u64); INT_TARGETS(b);
#define FLOAT_TARGETS(s) \
	extern uint64_t cast_##s##_i8(double); extern uint64_t cast_##s##_i16(double); \
	extern uint64_t cast_##s##_i32(double); extern uint64_t cast_##s##_i64(double); \
	extern uint64_t cast_##s##_u8(double); extern uint64_t cast_##s##_u16(double); \
	extern uint64_t cast_##s##_u32(double); extern uint64_t cast_##s##_u64(double); \
	extern double cast_##s##_f32(double); extern double cast_##s##_f64(double)
FLOAT_TARGETS(f32); FLOAT_TARGETS(f64);

#define INTEGER_FUNCTIONS(s) {cast_##s##_i8,cast_##s##_i16,cast_##s##_i32,cast_##s##_i64,cast_##s##_u8,cast_##s##_u16,cast_##s##_u32,cast_##s##_u64}
#define FLOAT_FUNCTIONS(s) {cast_##s##_f32,cast_##s##_f64}

static uint64_t normalise(uint64_t value, unsigned width, bool is_signed)
{
	if (width == 64)
		return value;
	uint64_t mask = (UINT64_C(1) << width) - 1;
	value &= mask;
	if (is_signed && (value & (UINT64_C(1) << (width - 1))))
		value |= ~mask;
	return value;
}

static double integer_float(uint64_t value, bool is_signed)
{
	if (is_signed && (value & (UINT64_C(1) << 63)))
		return -(double)((~value) + 1);
	return (double)value;
}

static uint64_t float_integer(double value, bool is_unsigned)
{
	if (isnan(value))
		return 0;
	if (is_unsigned) {
		if (value <= 0)
			return 0;
		if (value >= 0x1p64)
			return UINT64_MAX;
		return (uint64_t)value;
	}
	if (value >= 0x1p63)
		return UINT64_C(0x7fffffffffffffff);
	if (value <= -0x1p63)
		return UINT64_C(0x8000000000000000);
	return (uint64_t)(int64_t)value;
}

static bool same_float(double left, double right)
{
	return (isnan(left) && isnan(right)) ||
		(left == right && (left != 0 || signbit(left) == signbit(right)));
}

int check_casts(void)
{
	static const struct {
		const char *name;
		unsigned width;
		bool is_signed, is_bool;
		uint64_t (*integers[8])(uint64_t);
		double (*floats[2])(uint64_t);
	} integer_sources[] = {
#define INTEGER_ROW(s,w,sign,b) {#s,w,sign,b,INTEGER_FUNCTIONS(s),FLOAT_FUNCTIONS(s)}
		INTEGER_ROW(i8,8,true,false), INTEGER_ROW(i16,16,true,false),
		INTEGER_ROW(i32,32,true,false), INTEGER_ROW(i64,64,true,false),
		INTEGER_ROW(u8,8,false,false), INTEGER_ROW(u16,16,false,false),
		INTEGER_ROW(u32,32,false,false), INTEGER_ROW(u64,64,false,false),
		INTEGER_ROW(b,64,false,true)
	};
	static const uint64_t bits[] = {
		0,1,2,3,127,128,255,256,32767,32768,65535,65536,UINT64_C(16777217),
		UINT64_C(2147483648),UINT64_C(4294967295),UINT64_C(4294967297),
		UINT64_C(0x7fffffffffffffff),UINT64_C(0x8000000000000000),UINT64_MAX
	};
	static const unsigned widths[] = {8,16,32,64,8,16,32,64};
	for (size_t i = 0; i < sizeof integer_sources / sizeof integer_sources[0]; ++i) {
		for (size_t j = 0; j < sizeof bits / sizeof bits[0]; ++j) {
			uint64_t input = normalise(bits[j], integer_sources[i].width, integer_sources[i].is_signed);
			uint64_t value = integer_sources[i].is_bool ? (input != 0) : input;
			for (size_t target = 0; target < 8; ++target) {
				uint64_t expected = normalise(value,widths[target],target < 4);
				if (integer_sources[i].integers[target](input) != expected) {
					fprintf(stderr,"integer cast %s -> %zu failed for %#" PRIx64 "\n",integer_sources[i].name,target,input);
					return 1;
				}
			}
			double wide = integer_float(value,integer_sources[i].is_signed);
			if (!same_float(integer_sources[i].floats[0](input),(double)(float)wide) ||
				!same_float(integer_sources[i].floats[1](input),wide)) {
				fprintf(stderr,"integer-to-float cast %s failed for %#" PRIx64 "\n",integer_sources[i].name,input);
				return 1;
			}
		}
	}
	static const struct {
		const char *name;
		bool single;
		uint64_t (*integers[8])(double);
		double (*floats[2])(double);
	} float_sources[] = {
		{"f32",true,INTEGER_FUNCTIONS(f32),FLOAT_FUNCTIONS(f32)},
		{"f64",false,INTEGER_FUNCTIONS(f64),FLOAT_FUNCTIONS(f64)}
	};
	static const double values[] = {
		-INFINITY,-0x1p65,-0x1p63,-4294967296.75,-32768.5,-128.75,-1.75,-0.0,
		0.0,0.5,1.75,127.9,255.9,16777217.0,0x1.fffffep127,0x1p128,
		0x1p63,0x1p64,INFINITY,NAN,0x1p-1074,0x1p-149
	};
	for (size_t i = 0; i < sizeof float_sources / sizeof float_sources[0]; ++i) {
		for (size_t j = 0; j < sizeof values / sizeof values[0]; ++j) {
			double input = float_sources[i].single ? (double)(float)values[j] : values[j];
			for (size_t target = 0; target < 8; ++target) {
				uint64_t wide = float_integer(input,target >= 4);
				uint64_t expected = normalise(wide,widths[target],target < 4);
				if (float_sources[i].integers[target](input) != expected) {
					fprintf(stderr,"float cast %s -> %zu failed for %a\n",float_sources[i].name,target,input);
					return 1;
				}
			}
			if (!same_float(float_sources[i].floats[0](input),(double)(float)input) ||
				!same_float(float_sources[i].floats[1](input),input)) {
				fprintf(stderr,"float-to-float cast %s failed for %a\n",float_sources[i].name,input);
				return 1;
			}
		}
	}
	return 0;
}

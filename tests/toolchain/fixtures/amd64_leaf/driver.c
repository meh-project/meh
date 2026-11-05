#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <math.h>
#include <string.h>

#ifndef LEAF_PREFIX
#ifdef __APPLE__
#define LEAF_PREFIX "_leaf."
#else
#define LEAF_PREFIX "leaf."
#endif
#endif
#define FN(type, name, args) extern type name args __asm__(LEAF_PREFIX #name)
FN(int64_t, Minimum, (void));
FN(bool, Truth, (void));
FN(bool, Dead, (void));
FN(bool, DeadOr, (void));
FN(int64_t, Add, (int64_t, int64_t));
FN(int64_t, Sub, (int64_t, int64_t));
FN(uint64_t, Bits, (uint64_t, uint64_t));
FN(int64_t, Neg, (int64_t));
FN(uint64_t, Invert, (uint64_t));
FN(bool, SignedLess, (int64_t, int64_t));
FN(bool, UnsignedLess, (uint64_t, uint64_t));
FN(bool, Equal, (int64_t, int64_t));
FN(bool, NotEqual, (int64_t, int64_t));
FN(bool, LessEqual, (int64_t, int64_t));
FN(bool, Greater, (uint64_t, uint64_t));
FN(bool, GreaterEqual, (uint64_t, uint64_t));
FN(uint64_t, Left, (uint64_t, int64_t));
FN(uint64_t, Right, (uint64_t, int64_t));
FN(int64_t, SignedRight, (int64_t, int64_t));
FN(bool, Flag, (bool));
FN(bool, Logic, (bool, bool, bool));
FN(int64_t, Six, (int64_t, int64_t, int64_t, int64_t, int64_t, int64_t));
extern uint64_t dirty_flag(uint64_t);
FN(int64_t, Locals, (int64_t));
FN(int64_t, Shadow, (int64_t));
FN(int64_t, Hoist, (bool, int64_t));
FN(int64_t, Sum, (int64_t));
FN(int64_t, While, (int64_t));
FN(int64_t, Numeric, (int64_t));
FN(int64_t, Forever, (int64_t));
FN(int64_t, Nested, (int64_t));
FN(int64_t, Range, (int64_t));
FN(int64_t, RangeChange, (int64_t));
FN(uint64_t, UnsignedRange, (uint64_t, uint64_t));
FN(uint64_t, Compound, (uint64_t, uint64_t));
FN(int64_t, LoopShadow, (int64_t));
FN(int64_t, FalseLoop, (int64_t));
FN(bool, Toggle, (bool));
FN(int64_t, NoStep, (int64_t));
FN(int64_t, ExitBlock, (int64_t));
FN(int64_t, ExitBranches, (bool, int64_t));
FN(uint64_t, Eight, (uint64_t, uint64_t, uint64_t, uint64_t, uint64_t, uint64_t, uint64_t, uint64_t));
FN(int64_t, Seven, (int64_t, int64_t, int64_t, int64_t, int64_t, int64_t, int64_t));
FN(bool, BoolEight, (bool, bool, bool, bool, bool, bool, bool, bool));
FN(uint64_t, Calls, (uint64_t, uint64_t));
FN(uint64_t, CallLoop, (int64_t));
FN(bool, CallFlag, (bool));
FN(int64_t, CallCondition, (bool));
FN(uint64_t, CallEightOdd, (uint64_t));
FN(uint64_t, CallEightPending, (uint64_t));
FN(uint64_t, CallOrder, (void));
FN(int64_t, NarrowI8, (int64_t));
FN(int64_t, NarrowI16, (int64_t));
FN(int64_t, NarrowI32, (int64_t));
FN(uint64_t, NarrowU8, (uint64_t));
FN(uint64_t, NarrowU16, (uint64_t));
FN(uint64_t, NarrowU32, (uint64_t));
FN(int64_t, WrapSigned, (int64_t));
FN(uint64_t, WrapUnsigned, (uint64_t));
FN(uint64_t, NarrowReturn, (uint64_t, uint64_t));
FN(uint64_t, WideIntermediate, (uint64_t, uint64_t));
FN(uint64_t, NarrowCall, (uint64_t, uint64_t));
FN(int64_t, NarrowEight, (int64_t, int64_t, int64_t, uint64_t, uint64_t, uint64_t, int64_t, uint64_t));
FN(uint64_t, NarrowLoop, (void));
FN(uint64_t, NarrowRange, (void));
FN(int64_t, DiscardCast, (int64_t));
FN(double, FloatAdd, (double, double));
FN(double, FloatSub, (double, double));
FN(double, FloatMul, (double, double));
FN(double, FloatDiv, (double, double));
FN(double, FloatNeg, (double));
FN(bool, FloatEqual, (double, double));
FN(bool, FloatNotEqual, (double, double));
FN(bool, FloatLess, (double, double));
FN(bool, FloatLessEqual, (double, double));
FN(bool, FloatGreater, (double, double));
FN(bool, FloatGreaterEqual, (double, double));
FN(int64_t, FloatTruth, (double));
FN(bool, FloatNot, (double));
FN(double, FloatFromSigned, (int64_t));
FN(double, FloatFromUnsigned, (uint64_t));
FN(int64_t, FloatToSigned, (double));
FN(uint64_t, FloatToUnsigned, (double));
FN(int64_t, FloatToNarrow, (double));
FN(double, FloatMixed, (double, uint64_t));
FN(double, FloatMixedLeft, (uint64_t, double));
FN(double, FloatLocals, (int64_t));
FN(double, FloatLiteral, (void));
FN(double, FloatReturn, (int64_t));
FN(double, FloatCalls, (double));
FN(double, FloatImplicitCall, (int64_t));
FN(double, FloatEight, (double, double, double, double, double, double, double, double));
FN(double, FloatCallEight, (double));
FN(double, FloatSevenGP, (int64_t, int64_t, int64_t, int64_t, int64_t, int64_t, int64_t, double));
FN(double, FloatCallSevenGP, (int64_t));
FN(double, FloatAlternating, (double, int64_t, double, int64_t, double, int64_t, double, int64_t));
FN(double, FloatCallAlternating, (double));
FN(double, FloatRange, (double, double));
FN(double, FloatLoop, (double));
FN(double, Float32Cast, (double));
FN(double, Float32Call, (double));
FN(double, Float32Store, (double, double));
FN(double, Float32FromUnsigned, (uint64_t));
FN(double, FloatFromBool, (bool));
FN(uint64_t, Scramble, (uint64_t));
FN(double, FloatRecurrence, (double));
FN(int64_t, SignedProduct, (int64_t, int64_t));
FN(uint64_t, UnsignedProduct, (uint64_t, uint64_t));
FN(int64_t, ProductNarrow, (int64_t, int64_t));
FN(uint64_t, ProductWide, (uint64_t, uint64_t));
FN(int64_t, SignedQuotient, (int64_t));
FN(int64_t, SignedRemainder, (int64_t));
FN(uint64_t, UnsignedQuotient, (uint64_t));
FN(uint64_t, UnsignedRemainder, (uint64_t));
FN(uint64_t, ProductCompound, (uint64_t));
FN(int64_t, ConstantQuotient, (int64_t));
FN(int64_t, ConstantRemainder, (int64_t));
FN(uint64_t, Quotient, (uint64_t));
#define CHECK(x) do { if (!(x)) { fprintf(stderr, "amd64 leaf failed: %s, line %d\n", #x, __LINE__); return 1; } } while (0)

static uint64_t double_bits(double value)
{
	uint64_t bits;
	memcpy(&bits, &value, sizeof bits);
	return bits;
}

int main(void)
{
	CHECK(Minimum() == INT64_MIN); CHECK(Truth());
	CHECK(CallOrder() == 1793);
	CHECK(!Dead()); CHECK(DeadOr());
	CHECK(dirty_flag(UINT64_C(0xdeadbeef00000001)) == 1);
	CHECK(dirty_flag(UINT64_C(0xdeadbeef00000000)) == 0);
	const int64_t values[] = {0, 1, -1, INT64_MIN, INT64_MAX, 0x123456789abcdef};
	const int64_t counts[] = {0, 1, 63, 64, 65, 255, -1, INT64_MIN};
	for (unsigned i = 0; i < sizeof(values) / sizeof(values[0]); i++) {
		int64_t a = values[i]; uint64_t u = (uint64_t)a;
		CHECK(Neg(a) == (int64_t)(0 - u)); CHECK(Invert(u) == ~u);
		CHECK(Locals(a) == (int64_t)(u + 4)); CHECK(Shadow(a) == a); CHECK(FalseLoop(a) == a);
		CHECK(ExitBlock(a) == a);
		CHECK(CallEightOdd(u) == u + 1538);
		CHECK(CallEightPending(u) == u + 1539);
		CHECK(ExitBranches(true, a) == (int64_t)(u + 1)); CHECK(ExitBranches(false, a) == (int64_t)(u - 1));
		CHECK(Hoist(true, a) == (int64_t)(u + 3)); CHECK(Hoist(false, a) == (int64_t)(u - 4));
		for (unsigned j = 0; j < sizeof(values) / sizeof(values[0]); j++) {
			int64_t b = values[j]; uint64_t v = (uint64_t)b;
			CHECK(Add(a, b) == (int64_t)(u + v)); CHECK(Sub(a, b) == (int64_t)(u - v));
			CHECK(Bits(u, v) == ((u & v) ^ (u | v)));
			CHECK(Calls(u, v) == ((u ^ v) + (((u + 1) << 1) ^ (v + 2))));
			CHECK(Eight(u, v, 1, 2, 3, 4, 5, 6) == u + (v << 1) + 4 + 16 + 48 + 128 + 320 + 768);
			CHECK(Compound(u, v) == (((((u & v) | UINT64_C(1)) ^ v) << 1) >> 1));
			CHECK(SignedLess(a, b) == (a < b)); CHECK(UnsignedLess(u, v) == (u < v));
			CHECK(Equal(a, b) == (a == b)); CHECK(NotEqual(a, b) == (a != b));
			CHECK(LessEqual(a, b) == (a <= b)); CHECK(Greater(u, v) == (u > v)); CHECK(GreaterEqual(u, v) == (u >= v));
		}
		for (unsigned j = 0; j < sizeof(counts) / sizeof(counts[0]); j++) {
			int64_t b = counts[j]; unsigned shift = (unsigned)((uint64_t)b & 63);
			CHECK(Left(u, b) == (u << shift)); CHECK(Right(u, b) == (u >> shift)); CHECK(SignedRight(a, b) == (a >> shift));
		}
	}
	for (int a = 0; a < 2; a++) for (int b = 0; b < 2; b++) for (int c = 0; c < 2; c++) {
		CHECK(Flag(a) == a); CHECK(Logic(a, b, c) == (a && (b || !c)));
		CHECK(Toggle(a) == a);
		CHECK(CallFlag(a) == a); CHECK(CallCondition(a) == a);
		CHECK(BoolEight(a, b, c, false, false, false, false, true));
		CHECK(!BoolEight(a, b, c, true, true, true, true, true));
	}
	CHECK(Six(1, 2, 4, 3, 5, 6) == 63);
	CHECK(Six(4, 2, 1, 3, 5, 6) == ((4 - 2) ^ (1 - 3) ^ (5 - 6)));
	for (int64_t limit = -3; limit <= 20; limit++) {
		int64_t sum = 0, range = 0, changed = 0, nested = 0, shadow = 0;
		for (int64_t i = 0; i < limit; i++) { if (i == 3) continue; if (i == 7) break; sum += i; }
		for (int64_t i = 0; i <= limit; i++) { if (i == 2) continue; if (i == 6) break; range += i; }
		for (int64_t i = 0, end = limit; i <= end; i++, end--) changed += i;
		for (int64_t outer = 0; outer < limit; outer++) {
			for (int64_t inner = 0; inner < 4; inner++) { if (inner == 1) continue; if (inner == 3) break; nested += outer + inner; }
			if (outer != 3) nested++;
			shadow += outer + 10;
		}
		CHECK(Sum(limit) == sum); CHECK(Range(limit) == range); CHECK(RangeChange(limit) == changed);
		CHECK(Nested(limit) == nested); CHECK(LoopShadow(limit) == shadow);
		CHECK(While(limit) == (limit > 0 ? limit * (limit + 1) / 2 : 0));
		CHECK(NoStep(limit) == (limit > 0 ? limit * (limit - 1) / 2 : 0));
		CHECK(Forever(limit) == (limit > 0 ? limit : 0));
		if (limit >= 0) CHECK(Numeric(limit) == 0);
	}
	CHECK(LoopShadow(10000) == 50095000);
	const uint64_t narrow_values[] = {0, 1, 127, 128, 255, 256, 32767, 32768, 65535, 65536,
		UINT64_C(0x7fffffff), UINT64_C(0x80000000), UINT64_C(0xffffffff),
		UINT64_C(0x123456789abcdef0), UINT64_MAX};
	for (unsigned i = 0; i < sizeof narrow_values / sizeof narrow_values[0]; i++) {
		uint64_t value = narrow_values[i];
		int64_t s8 = (int64_t)(value & 255) - ((value & 128) ? 256 : 0);
		int64_t s16 = (int64_t)(value & 65535) - ((value & 32768) ? 65536 : 0);
		int64_t s32 = (int64_t)(value & UINT64_C(0xffffffff)) - ((value & UINT64_C(0x80000000)) ? INT64_C(4294967296) : 0);
		CHECK(NarrowI8((int64_t)value) == s8); CHECK(NarrowI16((int64_t)value) == s16);
		CHECK(NarrowI32((int64_t)value) == s32);
		CHECK(NarrowU8(value) == (value & 255)); CHECK(NarrowU16(value) == (value & 65535));
		CHECK(NarrowU32(value) == (value & UINT64_C(0xffffffff)));
	}
	CHECK(WrapSigned(120) == -116); CHECK(WrapUnsigned(250) == 14);
	CHECK(NarrowReturn(250, 250) == 244); CHECK(WideIntermediate(250, 250) == 500);
	CHECK(NarrowCall(250, 250) == 500);
	CHECK(NarrowEight(-5, -32000, -2000000000, 250, 65000, UINT64_C(4000000000), -7, 65535) == INT64_C(2000098773));
	CHECK(NarrowLoop() == 1521); CHECK(NarrowRange() == 1515); CHECK(DiscardCast(-257) == -257);
	CHECK(UnsignedRange(UINT64_MAX - 2, UINT64_MAX) == UINT64_MAX - 5);
	CHECK(UnsignedRange(10, 9) == 0); CHECK(UnsignedRange(0, 10) == 55);
	CHECK(UnsignedRange(UINT64_MAX, 0) == 0);
	CHECK(Seven(1, 2, 3, 4, 5, 6, 7) == 12);
	CHECK(CallLoop(10000) == 20000); CHECK(CallLoop(0) == 0);
	const double floats[] = {0.0, -0.0, 0.5, -0.5, 7.25, -16.125, 0x1p-1074, 0x1p1023, INFINITY, -INFINITY, NAN};
	for (unsigned i = 0; i < sizeof floats / sizeof floats[0]; i++) {
		double a = floats[i];
		CHECK(FloatTruth(a) == (a != 0.0)); CHECK(FloatNot(a) == !(a != 0.0));
		CHECK(double_bits(FloatNeg(a)) == (double_bits(a) ^ (UINT64_C(1) << 63)));
		if (isnan(a)) { CHECK(isnan(Float32Cast(a))); CHECK(isnan(Float32Call(a))); }
		else {
			CHECK(double_bits(Float32Cast(a)) == double_bits((double)(float)a));
			CHECK(double_bits(Float32Call(a)) == double_bits((double)(float)a));
		}
		for (unsigned j = 0; j < sizeof floats / sizeof floats[0]; j++) {
			double b = floats[j];
			CHECK(FloatEqual(a,b) == (a == b)); CHECK(FloatNotEqual(a,b) == (a != b));
			CHECK(FloatLess(a,b) == (a < b)); CHECK(FloatLessEqual(a,b) == (a <= b));
			CHECK(FloatGreater(a,b) == (a > b)); CHECK(FloatGreaterEqual(a,b) == (a >= b));
			double actual[] = {FloatAdd(a,b), FloatSub(a,b), FloatMul(a,b), FloatDiv(a,b)};
			double expected[] = {a+b, a-b, a*b, a/b};
			for (unsigned k = 0; k < 4; k++) {
				if (isnan(expected[k])) CHECK(isnan(actual[k]));
				else CHECK(double_bits(actual[k]) == double_bits(expected[k]));
			}
		}
	}
	for (unsigned i = 0; i < sizeof narrow_values / sizeof narrow_values[0]; i++) {
		uint64_t u = narrow_values[i]; int64_t s = (int64_t)u;
		CHECK(FloatFromSigned(s) == (double)s); CHECK(FloatFromUnsigned(u) == (double)u);
		CHECK(FloatMixed(0.25,u) == 0.25 + (double)u); CHECK(FloatMixedLeft(u,0.25) == (double)u - 0.25);
		CHECK(FloatReturn(s) == (double)s); CHECK(FloatImplicitCall(s) == (double)s + 0.5);
		CHECK(FloatLocals(s) == ((double)s + 0.25) * 2.0);
		CHECK(Float32FromUnsigned(u) == (double)(float)(double)u);
	}
	const double conversions[] = {0.0, -0.0, 0.5, -0.5, 127.75, 128.5, 255.5, 256.5, -257.25, 0x1p62, -0x1p63};
	for (unsigned i = 0; i < sizeof conversions / sizeof conversions[0]; i++) {
		double a = conversions[i]; int64_t s = (int64_t)a;
		CHECK(FloatToSigned(a) == s); CHECK(FloatToNarrow(a) == (int8_t)s);
		if (a >= 0.0) CHECK(FloatToUnsigned(a) == (uint64_t)a);
	}
	CHECK(FloatToUnsigned(0x1p63) == (UINT64_C(1) << 63));
	CHECK(FloatToUnsigned(0x1.fffffffffffffp63) == UINT64_C(0xfffffffffffff800));
	CHECK(FloatLiteral() == 0.12345678901234567); CHECK(FloatCalls(2.25) == 5.5);
	CHECK(Float32Cast(16777217.0) == 16777216.0); CHECK(Float32Cast(16777219.0) == 16777220.0);
	CHECK(Float32Cast(0x1p-150) == 0.0); CHECK(Float32Cast(0x1.8p-149) == 0x1p-148);
	CHECK(Float32Store(16777216.0,1.0) == 16777217.0);
	CHECK(FloatFromBool(false) == 0.0); CHECK(FloatFromBool(true) == 1.0);
	CHECK(FloatEight(1,2,3,4,5,6,7,8) == 36); CHECK(FloatCallEight(0.25) == 28.25);
	CHECK(FloatSevenGP(1,2,3,4,5,6,7,0.5) == 28.5); CHECK(FloatCallSevenGP(1) == 28.5);
	CHECK(FloatAlternating(8,1,2,3,4,5,6,7) == 4); CHECK(FloatCallAlternating(8) == 4);
	CHECK(FloatRange(0.5,3.5) == 8); CHECK(FloatRange(4,3) == 0);
	CHECK(FloatRange(NAN,3) == 0); CHECK(FloatRange(0,NAN) == 0);
	CHECK(double_bits(FloatLoop(-0.0)) == double_bits(-0.0)); CHECK(FloatLoop(5) == 0.0);
	for (unsigned i = 0; i < sizeof narrow_values / sizeof narrow_values[0]; i++) {
		uint64_t value = narrow_values[i];
		for (int step = 0; step < 64; step++) { value ^= value << 13; value ^= value >> 7; value ^= value << 17; }
		CHECK(Scramble(narrow_values[i]) == value);
	}
	for (int i = 0; i < 128; i++) {
		double value = i;
		for (int step = 0; step < 64; step++) value = value * 1.00001 + 0.125;
		CHECK(double_bits(FloatRecurrence(i)) == double_bits(value));
	}
	for (unsigned i = 0; i < sizeof narrow_values / sizeof narrow_values[0]; i++) {
		uint64_t u = narrow_values[i]; int64_t a = (int64_t)u;
		CHECK(ConstantQuotient(a) == a / 3); CHECK(ConstantRemainder(a) == a % 3);
		CHECK(Quotient(u) == (u * UINT64_C(17)) / 7);
		CHECK(SignedQuotient(a) == a / -3); CHECK(SignedRemainder(a) == a % -3);
		CHECK(UnsignedQuotient(u) == u / 7); CHECK(UnsignedRemainder(u) == u % 7);
		CHECK(ProductCompound(u) == ((u * UINT64_C(17)) / 7) % 13);
		for (unsigned j = 0; j < sizeof narrow_values / sizeof narrow_values[0]; j++) {
			uint64_t v = narrow_values[j]; int64_t b = (int64_t)v;
			__int128 product = (__int128)a * b;
			if (product >= INT64_MIN && product <= INT64_MAX) CHECK(SignedProduct(a,b) == (int64_t)product);
			CHECK(UnsignedProduct(u,v) == u * v);
		}
	}
	CHECK(ProductNarrow(20,20) == -112); CHECK(ProductWide(250,250) == 62500);
#ifdef LEAF_EXPECT_INTERPOSITION
	extern unsigned weighted_override_hits;
	extern uint64_t trace_order;
	CHECK(weighted_override_hits > 0);
	CHECK(trace_order == UINT64_C(12345678));
#endif
	puts("amd64 leaf scalar execution passed");
	return 0;
}

#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>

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
#define CHECK(x) do { if (!(x)) { fprintf(stderr, "amd64 leaf failed: %s, line %d\n", #x, __LINE__); return 1; } } while (0)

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
	CHECK(UnsignedRange(UINT64_MAX - 2, UINT64_MAX) == UINT64_MAX - 5);
	CHECK(UnsignedRange(10, 9) == 0); CHECK(UnsignedRange(0, 10) == 55);
	CHECK(UnsignedRange(UINT64_MAX, 0) == 0);
	CHECK(Seven(1, 2, 3, 4, 5, 6, 7) == 12);
	CHECK(CallLoop(10000) == 20000); CHECK(CallLoop(0) == 0);
#ifdef LEAF_EXPECT_INTERPOSITION
	extern unsigned weighted_override_hits;
	extern uint64_t trace_order;
	CHECK(weighted_override_hits > 0);
	CHECK(trace_order == UINT64_C(12345678));
#endif
	puts("amd64 leaf scalar execution passed");
	return 0;
}

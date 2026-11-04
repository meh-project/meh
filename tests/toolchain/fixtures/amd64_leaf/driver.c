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
#define CHECK(x) do { if (!(x)) { fprintf(stderr, "amd64 leaf failed: %s, line %d\n", #x, __LINE__); return 1; } } while (0)

int main(void)
{
	CHECK(Minimum() == INT64_MIN); CHECK(Truth());
	CHECK(!Dead()); CHECK(DeadOr());
	CHECK(dirty_flag(UINT64_C(0xdeadbeef00000001)) == 1);
	CHECK(dirty_flag(UINT64_C(0xdeadbeef00000000)) == 0);
	const int64_t values[] = {0, 1, -1, INT64_MIN, INT64_MAX, 0x123456789abcdef};
	const int64_t counts[] = {0, 1, 63, 64, 65, 255, -1, INT64_MIN};
	for (unsigned i = 0; i < sizeof(values) / sizeof(values[0]); i++) {
		int64_t a = values[i]; uint64_t u = (uint64_t)a;
		CHECK(Neg(a) == (int64_t)(0 - u)); CHECK(Invert(u) == ~u);
		for (unsigned j = 0; j < sizeof(values) / sizeof(values[0]); j++) {
			int64_t b = values[j]; uint64_t v = (uint64_t)b;
			CHECK(Add(a, b) == (int64_t)(u + v)); CHECK(Sub(a, b) == (int64_t)(u - v));
			CHECK(Bits(u, v) == ((u & v) ^ (u | v)));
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
	}
	CHECK(Six(1, 2, 4, 3, 5, 6) == 63);
	CHECK(Six(4, 2, 1, 3, 5, 6) == ((4 - 2) ^ (1 - 3) ^ (5 - 6)));
	puts("amd64 leaf scalar execution passed");
	return 0;
}

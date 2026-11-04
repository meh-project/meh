#include <math.h>
#include <stdint.h>
#include <stdio.h>
#ifdef __APPLE__
#define LABEL "_mehfn.ranges."
#else
#define LABEL "mehfn.ranges."
#endif
extern uint8_t u8(uint8_t, uint8_t) __asm__(LABEL "U8");
extern uint64_t u64(uint64_t, uint64_t) __asm__(LABEL "U64");
extern int16_t i16(int16_t, int16_t) __asm__(LABEL "I16");
// Meh's existing internal LLVM ABI carries float32 values in double registers.
extern double f32(double, double) __asm__(LABEL "F32");
extern int64_t no_post(int64_t) __asm__(LABEL "NoPost");
extern uint8_t literal(void) __asm__(LABEL "Literal");
#define CHECK(x) do { if (!(x)) { fprintf(stderr, "LLVM range failed: %s\n", #x); return 1; } } while (0)
int main(void)
{
	CHECK(u64(UINT64_MAX - 2, UINT64_MAX) == UINT64_MAX - 5); CHECK(u64(UINT64_MAX, 0) == 0);
	CHECK(u8(250, 255) == 235); CHECK(u8(0, 3) == 6); CHECK(u8(10, 9) == 0);
	CHECK(i16(-3, 1) == -5); CHECK(i16(32766, 32767) == -3); CHECK(i16(4, 3) == 0);
	CHECK(f32(1.5f, 3.5f) == 7.5f); CHECK(f32(4.f, 3.f) == 0.f); CHECK(f32(NAN, 3.f) == 0.f);
	CHECK(no_post(5) == 10); CHECK(no_post(0) == 0); CHECK(no_post(-2) == 0);
	CHECK(literal() == 6);
	puts("LLVM typed ranges and omitted post clauses passed");
	return 0;
}

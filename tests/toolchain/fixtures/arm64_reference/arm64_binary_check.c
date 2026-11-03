#include <inttypes.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

#define DECL(n) extern uint64_t binary_u##n(uint64_t, uint64_t); extern uint64_t binary_s##n(uint64_t, uint64_t);
DECL(0) DECL(1) DECL(2) DECL(3) DECL(4) DECL(5) DECL(6) DECL(7)
DECL(8) DECL(9) DECL(10) DECL(11) DECL(12) DECL(13) DECL(14) DECL(15)
extern uint64_t operand0(uint64_t, uint64_t), operand1(uint64_t, uint64_t), operand2(uint64_t, uint64_t), operand3(uint64_t, uint64_t);
extern uint64_t immediate_add0(uint64_t), immediate_add1(uint64_t), immediate_add2(uint64_t);
extern uint64_t immediate_sub0(uint64_t), immediate_sub1(uint64_t), immediate_sub2(uint64_t);
typedef uint64_t (*operation)(uint64_t, uint64_t);
static operation functions[2][16] = {
	{binary_u0, binary_u1, binary_u2, binary_u3, binary_u4, binary_u5, binary_u6, binary_u7,
	 binary_u8, binary_u9, binary_u10, binary_u11, binary_u12, binary_u13, binary_u14, binary_u15},
	{binary_s0, binary_s1, binary_s2, binary_s3, binary_s4, binary_s5, binary_s6, binary_s7,
	 binary_s8, binary_s9, binary_s10, binary_s11, binary_s12, binary_s13, binary_s14, binary_s15}
};

static uint64_t reference(int op, int signed_op, uint64_t a, uint64_t b)
{
	int64_t sa, sb;
	memcpy(&sa, &a, sizeof sa); memcpy(&sb, &b, sizeof sb);
	unsigned shift = b & 63;
	switch (op) {
	case 0: return a + b;
	case 1: return a - b;
	case 2: return a * b;
	case 3: return a & b;
	case 4: return a | b;
	case 5: return a ^ b;
	case 6: return a << shift;
	case 7:
		if (signed_op && sa < 0 && shift) return (a >> shift) | (UINT64_MAX << (64 - shift));
		return a >> shift;
	case 8: case 9:
		/* Test the unguarded A64 operation, including its defined exceptional results. */
		if (!b) return op == 8 ? 0 : a;
		if (!signed_op) return op == 8 ? a / b : a % b;
		if (sa == INT64_MIN && sb == -1) return op == 8 ? a : 0;
		return op == 8 ? (uint64_t)(sa / sb) : (uint64_t)(sa % sb);
	case 10: return a == b;
	case 11: return a != b;
	case 12: return signed_op ? sa < sb : a < b;
	case 13: return signed_op ? sa <= sb : a <= b;
	case 14: return signed_op ? sa > sb : a > b;
	case 15: return signed_op ? sa >= sb : a >= b;
	}
	return 0;
}

int main(void)
{
	uint64_t values[] = {
		0, 1, 2, 3, 7, 8, 15, 16, 31, 32, 63, 64, 65, 127, 128, 255, 256,
		UINT32_MAX, UINT64_C(0x80000000), UINT64_C(0x100000000),
		INT64_MAX, UINT64_C(0x8000000000000000), UINT64_C(0x8000000000000001),
		UINT64_MAX, UINT64_MAX - 1, UINT64_C(0xaaaaaaaaaaaaaaaa), UINT64_C(0x5555555555555555)
	};
	uint64_t (*immediates[2][3])(uint64_t) = {
		{immediate_add0, immediate_add1, immediate_add2}, {immediate_sub0, immediate_sub1, immediate_sub2}
	};
	uint64_t constants[] = {0, 1, 4095};
	operation operands[] = {operand0, operand1, operand2, operand3};
	for (size_t i = 0; i < sizeof values / sizeof *values; i++) {
		for (int subtract = 0; subtract < 2; subtract++) {
			for (int index = 0; index < 3; index++) {
				uint64_t expected = subtract ? values[i] - constants[index] : values[i] + constants[index];
				if (immediates[subtract][index](values[i]) != expected) {
					fprintf(stderr, "immediate %d/%d failed\n", subtract, index); return 1;
				}
			}
		}
		for (size_t j = 0; j < sizeof values / sizeof *values; j++) {
			for (size_t index = 0; index < sizeof operands / sizeof *operands; index++) {
				if (operands[index](values[i], values[j]) != values[i] - values[j]) {
					fprintf(stderr, "operand save/restore %zu failed\n", index); return 1;
				}
			}
		}
	}
	for (int signed_op = 0; signed_op < 2; signed_op++) {
		for (int op = 0; op < 16; op++) {
			for (size_t i = 0; i < sizeof values / sizeof *values; i++) {
				for (size_t j = 0; j < sizeof values / sizeof *values; j++) {
					uint64_t expected = reference(op, signed_op, values[i], values[j]);
					uint64_t actual = functions[signed_op][op](values[i], values[j]);
					if (actual != expected) {
						fprintf(stderr, "binary %d/%d a=%016" PRIx64 " b=%016" PRIx64 " got=%016" PRIx64 " want=%016" PRIx64 "\n",
							signed_op, op, values[i], values[j], actual, expected);
						return 1;
					}
				}
			}
		}
	}
	puts("ARM64 integer operators: C runtime reference passed");
	return 0;
}

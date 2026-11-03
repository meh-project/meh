#include <stdint.h>
#define DEAD_STORE(n) extern uint64_t dead_store_##n(uint64_t, uint64_t, uint64_t, uint64_t)
DEAD_STORE(0); DEAD_STORE(1); DEAD_STORE(2); DEAD_STORE(3); DEAD_STORE(4); DEAD_STORE(5);
extern double dead_store_6(double, double);
extern uint64_t cfg_call_0(uint64_t, uint64_t), cfg_call_1(uint64_t, uint64_t);
extern uint64_t cfg_call_2(const uint64_t *, uint64_t);
extern uint64_t inline_leaf_clones(uint64_t, uint64_t);
extern uint64_t cfg_copy_branch(uint64_t, uint64_t, uint64_t), cfg_copy_loop(uint64_t, uint64_t, uint64_t);
extern uint64_t cfg_copy_partial(uint64_t, uint64_t), cfg_copy_word(uint64_t);
extern uint64_t cfg_copy_argument(uint64_t, uint64_t, uint64_t), cfg_copy_argument_word(uint64_t, uint64_t);
extern uint64_t cfg_copy_hidden(uint64_t, uint64_t, uint64_t, uint64_t);
#include <stdio.h>
#include <string.h>

#define DECLARE(width, offset) extern uint64_t raw_##width##_##offset(void *, uint64_t)
DECLARE(1, 0); DECLARE(1, 1); DECLARE(1, 4095);
DECLARE(2, 0); DECLARE(2, 2); DECLARE(2, 8190);
DECLARE(4, 0); DECLARE(4, 4); DECLARE(4, 16380);
DECLARE(8, 0); DECLARE(8, 8); DECLARE(8, 32760);
extern double raw_float_0(void *, double), raw_float_8(void *, double), raw_float_32760(void *, double);
extern uint64_t raw_owner_0(uint64_t, uint64_t), raw_owner_1(uint64_t, uint64_t);
#define DECL_MEM(w, s) extern uint64_t copy_memory_##w##_##s(void *, uint64_t, const uint64_t *);
#define DECL_MEM_WIDTH(w) DECL_MEM(w,0) DECL_MEM(w,1) DECL_MEM(w,2) DECL_MEM(w,3) DECL_MEM(w,4) DECL_MEM(w,5)
DECL_MEM_WIDTH(1) DECL_MEM_WIDTH(2) DECL_MEM_WIDTH(4) DECL_MEM_WIDTH(8)

int check_raw_access(void)
{
	const uint64_t branch_words[] = {0, 1, 7, 0x8000000000000000ULL, 0x123456789abcdef0ULL, UINT64_MAX};
	for (size_t i = 0; i < sizeof branch_words / sizeof *branch_words; i++) {
		if (dead_store_0(0, branch_words[i], 3, 4) != branch_words[i] ||
			dead_store_1(1, branch_words[i], 3, 4) != branch_words[i] ||
			dead_store_1(0, 2, branch_words[i], 4) != branch_words[i] ||
			dead_store_2(1, branch_words[i], 3, 4) != branch_words[i] ||
			dead_store_2(0, 2, 3, branch_words[i]) != branch_words[i] ||
			dead_store_4(0, branch_words[i], 3, 4) != branch_words[i] ||
			dead_store_5(0, branch_words[i], 3, 4) != branch_words[i] + 4) {
			fprintf(stderr, "dead scalar store/branch/outgoing argument failed: %zu\n", i); return 1;
		}
		for (uint64_t count = 1; count <= 5; count++) {
			if (dead_store_3(count, branch_words[i], 3, 4) != branch_words[i] + count) {
				fprintf(stderr, "dead scalar store loop failed: %zu\n", i); return 1;
			}
		}
		double input, result;
		memcpy(&input, &branch_words[i], sizeof input);
		result = dead_store_6(123.0, input);
		if (memcmp(&input, &result, sizeof input)) {
			fprintf(stderr, "dead floating store changed bits: %zu\n", i); return 1;
		}
		if (cfg_call_0(branch_words[i], UINT64_MAX) != branch_words[i] ||
			cfg_call_1(branch_words[i], UINT64_MAX) != ((branch_words[i] & ~UINT64_C(0xffff0000)) | UINT64_C(0x7b0000)) ||
			cfg_call_2(&branch_words[i], UINT64_MAX) != branch_words[i]) {
			fprintf(stderr, "CFG call scratch use failed: %zu\n", i); return 1;
		}
		if (cfg_copy_word(branch_words[i]) != (uint32_t)branch_words[i]) {
			fprintf(stderr, "CFG word overwrite failed: %zu\n", i); return 1;
		}
		for (size_t j = 0; j < sizeof branch_words / sizeof *branch_words; j++) {
			if (cfg_copy_partial(branch_words[i], branch_words[j]) !=
				(branch_words[i] ? UINT64_C(0x1234000000005678) : branch_words[j]) ||
				cfg_copy_argument_word(branch_words[i], branch_words[j]) != (uint32_t)branch_words[j]) {
				fprintf(stderr, "CFG partial word/branch failed: %zu/%zu\n", i, j); return 1;
			}
			for (size_t k = 0; k < sizeof branch_words / sizeof *branch_words; k++) {
				if (cfg_copy_branch(branch_words[i], branch_words[j], branch_words[k]) !=
					(branch_words[i] ? branch_words[j] : branch_words[k]) ||
					cfg_copy_hidden(branch_words[i], UINT64_MAX, branch_words[j], branch_words[k]) !=
					(branch_words[i] ? branch_words[j] : branch_words[k]) ||
					cfg_copy_argument(branch_words[i], branch_words[j], branch_words[k]) != branch_words[k]) {
					fprintf(stderr, "CFG branch join failed: %zu/%zu/%zu\n", i, j, k); return 1;
				}
			}
			for (uint64_t count = 0; count < 18; count++) {
				if (cfg_copy_loop(count, branch_words[i], branch_words[j]) != count * branch_words[i]) {
					fprintf(stderr, "CFG loop failed: %llu/%zu/%zu\n", (unsigned long long)count, i, j); return 1;
				}
			}
			uint64_t first = branch_words[i] ? branch_words[i] ^ branch_words[j] : 7;
			uint64_t expected = first ? first ^ branch_words[j] : 7;
			if (inline_leaf_clones(branch_words[i], branch_words[j]) != expected) {
				fprintf(stderr, "independent leaf branches/returns failed: %zu/%zu\n", i, j); return 1;
			}
		}
	}
	static unsigned char memory[32784], expected[sizeof memory];
	struct { size_t width, offset; uint64_t (*run)(void *, uint64_t); } cases[] = {
#define CASE(width, offset) {width, offset, raw_##width##_##offset}
		CASE(1, 0), CASE(1, 1), CASE(1, 4095), CASE(2, 0), CASE(2, 2), CASE(2, 8190),
		CASE(4, 0), CASE(4, 4), CASE(4, 16380), CASE(8, 0), CASE(8, 8), CASE(8, 32760)
	};
	uint64_t values[] = {0, 1, UINT64_MAX, UINT64_C(0x80000000800180ff), UINT64_C(0x0123456789abcdef)};
	struct { size_t width; int zero; uint64_t (*run)(void *, uint64_t, const uint64_t *); } copies[] = {
#define MEM(w, s) {w, s == 5, copy_memory_##w##_##s}
#define MEM_WIDTH(w) MEM(w,0), MEM(w,1), MEM(w,2), MEM(w,3), MEM(w,4), MEM(w,5)
		MEM_WIDTH(1), MEM_WIDTH(2), MEM_WIDTH(4), MEM_WIDTH(8)
	};
	for (size_t i = 0; i < sizeof copies / sizeof *copies; i++) {
		for (size_t j = 0; j < sizeof values / sizeof *values; j++) {
			uint64_t alternate = UINT64_C(0x123456789abcdef0);
			uint64_t value = copies[i].zero ? 0 : values[j], result = 0;
			memset(memory, 0xa5, sizeof memory); memcpy(expected, memory, sizeof memory);
			memcpy(expected, &value, copies[i].width); memcpy(&result, &value, copies[i].width);
			if (copies[i].run(memory, values[j], &alternate) != result || memcmp(memory, expected, sizeof memory) ||
				alternate != UINT64_C(0x123456789abcdef0)) {
				fprintf(stderr, "memory register copy case %zu input %zu failed\n", i, j); return 1;
			}
		}
	}
	for (size_t i = 0; i < sizeof values / sizeof *values; i++) {
		for (size_t j = 0; j < sizeof values / sizeof *values; j++) {
			if (raw_owner_0(values[i], values[j]) != values[i] || raw_owner_1(values[i], values[j]) != (values[i] ^ values[j])) {
				fprintf(stderr, "raw previous-owner transfer %zu/%zu failed\n", i, j); return 1;
			}
		}
	}
	for (size_t i = 0; i < sizeof cases / sizeof *cases; i++) {
		for (size_t j = 0; j < sizeof values / sizeof *values; j++) {
			memset(memory, 0xa5, sizeof memory); memcpy(expected, memory, sizeof memory);
			memcpy(expected + cases[i].offset, &values[j], cases[i].width);
			uint64_t result = 0; memcpy(&result, &values[j], cases[i].width);
			if (cases[i].run(memory, values[j]) != result || memcmp(memory, expected, sizeof memory)) {
				fprintf(stderr, "raw width %zu offset %zu input %zu failed\n", cases[i].width, cases[i].offset, j); return 1;
			}
		}
	}
	struct { size_t offset; double (*run)(void *, double); } floating[] = {{0, raw_float_0}, {8, raw_float_8}, {32760, raw_float_32760}};
	uint64_t patterns[] = {0, UINT64_C(0x8000000000000000), UINT64_C(0x3ff0000000000000), UINT64_C(0x7ff0000000000000), UINT64_C(0x7ff8123456789abc)};
	for (size_t i = 0; i < sizeof floating / sizeof *floating; i++) {
		for (size_t j = 0; j < sizeof patterns / sizeof *patterns; j++) {
			double input; memcpy(&input, &patterns[j], sizeof input);
			memset(memory, 0xa5, sizeof memory); memcpy(expected, memory, sizeof memory);
			memcpy(expected + floating[i].offset, &input, sizeof input);
			double output = floating[i].run(memory, input);
			if (memcmp(&input, &output, sizeof input) || memcmp(memory, expected, sizeof memory)) {
				fprintf(stderr, "raw floating offset %zu pattern %zu failed\n", floating[i].offset, j); return 1;
			}
		}
	}
	return 0;
}

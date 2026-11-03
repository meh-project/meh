#include <inttypes.h>
#include <stdint.h>
#include <stdio.h>

#define DECLARE(depth, n) extern uint64_t binding_value_##depth##_##n(uint64_t)
#define DECLARE_DEPTH(d) \
	DECLARE(d, 0); DECLARE(d, 1); DECLARE(d, 2); DECLARE(d, 3); \
	DECLARE(d, 4); DECLARE(d, 5); DECLARE(d, 6); DECLARE(d, 7)
DECLARE_DEPTH(1);
DECLARE_DEPTH(2);

int check_variant_bindings(void)
{
	uint64_t (*functions[][8])(uint64_t) = {
#define ROW(d) {binding_value_##d##_0, binding_value_##d##_1, binding_value_##d##_2, binding_value_##d##_3, binding_value_##d##_4, binding_value_##d##_5, binding_value_##d##_6, binding_value_##d##_7}
		ROW(1), ROW(2)
	};
	static const uint64_t values[] = {0, 1, 4, UINT64_C(0x123456789abcdef0), UINT64_C(0x8000000000000000), UINT64_MAX};
	for (size_t depth = 0; depth < 2; depth++) {
		for (size_t kind = 0; kind < 8; kind++) {
			for (size_t i = 0; i < sizeof values / sizeof *values; i++) {
				uint64_t expected = kind == 6 ? 42 : values[i];
				uint64_t actual = functions[depth][kind](values[i]);
				if (actual != expected) {
					fprintf(stderr, "variant binding: depth=%zu kind=%zu input=%" PRIu64 " expected=%" PRIu64 " actual=%" PRIu64 "\n", depth + 1, kind, values[i], expected, actual);
					return 1;
				}
			}
		}
	}
	return 0;
}

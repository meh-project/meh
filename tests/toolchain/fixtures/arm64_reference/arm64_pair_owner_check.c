#include <stdint.h>
#include <stdio.h>

extern void initial_release_reset(void), initial_release_pair_mode(void), initial_release_observe(uint64_t *, uint64_t *, uint64_t *), initial_release_pair_observe(uint64_t *, uint64_t *);
struct tuple_pair { uint64_t first, second; };
#define PAIR(n) extern struct tuple_pair pair_owner_##n##_0(uint64_t, uint64_t, uint64_t, uint64_t, uint64_t, uint64_t *), pair_owner_##n##_1(uint64_t, uint64_t, uint64_t, uint64_t, uint64_t, uint64_t *); extern void pair_release_##n(uint64_t, uint64_t, const uint64_t *)
PAIR(0); PAIR(1); PAIR(2); PAIR(3);

int check_pair_owners(void)
{
	struct tuple_pair (*stores[4][2])(uint64_t, uint64_t, uint64_t, uint64_t, uint64_t, uint64_t *) = {
#define ROW(n) {pair_owner_##n##_0, pair_owner_##n##_1}
		ROW(0), ROW(1), ROW(2), ROW(3)
	};
	void (*release[])(uint64_t, uint64_t, const uint64_t *) = {pair_release_0, pair_release_1, pair_release_2, pair_release_3};
	uint64_t values[] = {0, 1, UINT64_MAX, UINT64_C(0x8000000000000000)};
	for (unsigned mask = 0; mask < 4; mask++) {
		for (unsigned borrowing = 0; borrowing < 2; borrowing++) {
			for (unsigned i = 0; i < sizeof values / sizeof *values; i++) {
				for (unsigned j = 0; j < sizeof values / sizeof *values; j++) {
					for (unsigned f = 0; f < sizeof values / sizeof *values; f++) {
						uint64_t next = values[(i + 1) % 4], old_second = values[(j + 1) % 4], flag_after = 123;
						uint64_t count, last, installed, first, installed_second;
						initial_release_reset(); initial_release_pair_mode();
						struct tuple_pair result = stores[mask][borrowing](values[i], next, values[j], old_second, values[f], &flag_after);
						initial_release_observe(&count, &last, &installed); initial_release_pair_observe(&first, &installed_second);
						unsigned lanes = (mask & 1) + ((mask >> 1) & 1);
						uint64_t expected = borrowing && values[f] == 0 ? 0 : lanes;
						if (result.first != values[i] || result.second != next || count != expected || flag_after != (mask != 0 && borrowing ? 1 : values[f]) ||
							(expected && (first != ((mask & 1) ? values[j] : old_second) || last != ((mask & 2) ? old_second : values[j]) || installed != values[i] || installed_second != next))) {
							fprintf(stderr, "pair owner mask %u borrowed %u input %u/%u/%u failed\n", mask, borrowing, i, j, f); return 1;
						}
					}
				}
			}
		}
		for (unsigned i = 0; i < sizeof values / sizeof *values; i++) {
			uint64_t second = values[(i + 1) % 4], home[] = {17, 29}, count, last, installed, first, other;
			initial_release_reset(); initial_release_pair_mode(); release[mask](values[i], second, home);
			initial_release_observe(&count, &last, &installed); initial_release_pair_observe(&first, &other);
			if (count != (mask & 1) + ((mask >> 1) & 1) || (count && (first != ((mask & 1) ? values[i] : second) || last != ((mask & 2) ? second : values[i]) || installed != home[0] || other != home[1]))) {
				fprintf(stderr, "pair release mask %u input %u failed\n", mask, i); return 1;
			}
		}
	}
	return 0;
}

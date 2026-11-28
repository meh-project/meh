#include <stdbool.h>
#include <stdint.h>

typedef struct { double value; } Real;
typedef struct { bool a, b, c; } Odd;
typedef struct { int64_t count; double scale; } Mixed;
typedef struct { Mixed head; int64_t tail; } Large;

int _fltused;

Mixed drive_record(Mixed value, Mixed (*rescale)(Mixed, double, int32_t))
{
	return rescale(value, 2.5, -1);
}

int64_t drive_callbacks(int64_t seed, Real (*gain)(Real), Odd (*rotate)(Odd),
	Mixed (*rescale)(Mixed, double, int32_t),
	Large (*extend)(int64_t, double, int64_t, int64_t, int64_t, int64_t, Large, int64_t))
{
	Real real = gain((Real){1.25});
	if (real.value != 3.25) return 1;
	Odd odd = rotate((Odd){true, false, false});
	if (odd.a || !odd.b || odd.c) return 2;
	Mixed mixed = rescale((Mixed){seed, 1.25}, 2.5, -1);
	if (mixed.count != 4 || mixed.scale != 3.75) return 3;
	Large original = {{seed, 1.25}, 100};
	Large large = extend(1, 2.5, 3, 5, 7, 9, original, 11);
	if (large.head.count != 41 || large.head.scale != 3.75 || large.tail != 111) return 4;
	if (original.head.count != 5 || original.head.scale != 1.25 || original.tail != 100) return 5;
	return 73;
}

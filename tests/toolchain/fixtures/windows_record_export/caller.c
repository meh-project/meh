#include "records.h"

int _fltused;

long long check_exports(void)
{
	Real real = records_Gain((Real){1.25});
	if (real.value != 3.25) return 1;
	Odd odd = records_Rotate((Odd){true, false, false});
	if (odd.a || !odd.b || odd.c) return 2;
	Large original = {{5, 1.25}, 100};
	Large large = records_Extend(1, 2.5, 3, 5, 7, 9, original, 11);
	if (large.head.count != 41 || large.head.scale != 3.75 || large.tail != 111) return 3;
	if (records_Count(large) != 152 || records_Count(original) != 105) return 4;
	return 73;
}

#include <stdint.h>
extern long value, weak_value, zero_value[4];
extern long read_value(void), call_value(void), got_value(void), tls_value(void);
extern long local_path(void), cross_path(void), branch_addend(void), call_result(void);
extern long immediate_value(void);
extern long shift_value(void);
extern long *address(void), *negative_address(void), **got_address(void), *pointer, *negative_pointer;
extern intptr_t difference;
extern int32_t difference32, got_relative;
extern long local_sections(void), (*absolute_pointer)(void);
extern unsigned char *local_address(void);
extern unsigned char *negative1(void), *negative2(void), *negative4(void);
int main(void) {
	if (immediate_value() != -2147483648L) return 10;
	if (shift_value() != -1L) return 11;
	if (read_value() != 61 || (uintptr_t)address() != (uintptr_t)&value + 8 || (uintptr_t)negative_address() != (uintptr_t)&value - 8) return 1;
	if (call_value() != 79 || call_result() != 79 || got_value() != 61 || *got_address() != &value || tls_value() != 73) return 2;
	if (local_path() != 42 || cross_path() != 87 || branch_addend() != 91) return 3;
	if (local_sections() != 43 || absolute_pointer() != 43 || local_address()[1] != 123) return 8;
	if ((uintptr_t)negative1() != (uintptr_t)&value-1 || (uintptr_t)negative2() != (uintptr_t)&value-2 || (uintptr_t)negative4() != (uintptr_t)&value-4) return 9;
	if ((uintptr_t)pointer != (uintptr_t)&value + 8 || (uintptr_t)negative_pointer != (uintptr_t)&value - 8) return 4;
	intptr_t delta = (intptr_t)&pointer - (intptr_t)&read_value;
	if (difference != delta + 7 || difference32 != delta - 7) return 5;
	long **slot = (long **)((intptr_t)&got_relative + 4 + got_relative);
	if (*slot != &value || weak_value != 42 || zero_value[0] != 0 || zero_value[3] != 0) return 6;
	value = 83;
	return read_value() == 83 && got_value() == 83 ? 0 : 7;
}

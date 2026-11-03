#include <stdint.h>
extern long value, counter, weak_value, zero_value[4];
extern short short_value;
extern int int_value;
extern long read_value(void), call_value(void), got_value(void), tls_value(void);
extern long *address(void), **got_address(void), *pointer, *negative_pointer;
extern intptr_t difference;
extern int32_t difference32;
extern void signed1(void), signed2(void), signed4(void);
int main(void) {
	if (read_value() != 61 || address() != &value || call_value() != 79) return 1;
	if (got_value() != 61 || *got_address() != &value || tls_value() != 73) return 2;
	if ((uintptr_t)pointer != (uintptr_t)&value + 8 || (uintptr_t)negative_pointer != (uintptr_t)&value - 8) return 3;
	intptr_t delta = (intptr_t)&pointer - (intptr_t)&read_value;
	if (difference != delta + 7 || difference32 != delta - 7) return 4;
	signed1(); signed1(); signed2(); signed4();
	if (counter != 2 || short_value != 1234 || int_value != 5678) return 5;
	if (weak_value != 42 || zero_value[0] != 0 || zero_value[3] != 0) return 6;
	value = 83;
	return read_value() == 83 && got_value() == 83 ? 0 : 7;
}

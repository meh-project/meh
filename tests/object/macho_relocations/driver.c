#include <stdint.h>
extern int call(void), branch_addend(int);
extern long values[3], *pointer, diff64;
extern int32_t diff32, got_relative;
extern void *address_addend(void), *address_minus(void), *address_got(void);
extern long *tls_address(void);
int main(void) {
	if (call() != 42 || branch_addend(77) != 77) return 1;
	if ((uintptr_t)address_addend() != (uintptr_t)values + 4104) return 2;
	if ((uintptr_t)address_minus() != (uintptr_t)values - 8) return 3;
	if (address_got() != values || pointer != values + 1 || *pointer != 25) return 4;
	intptr_t expected = (intptr_t)(uintptr_t)values - (intptr_t)(uintptr_t)call + 4;
	if (diff64 != expected || diff32 != (int32_t)expected) return 5;
	void **slot = (void **)((char *)&got_relative + got_relative);
	if (*slot != values) return 6;
	long *local = tls_address();
	if (*local != 91) return 7;
	*local = 123;
	return *tls_address() == 123 ? 0 : 8;
}

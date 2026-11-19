#include "example.h"

extern int puts(const char *);

int main(void)
{
	if (example_add(14, 2) != 21 || example_add(-3, -1) != 17) return 1;
	if (example_mixed(1, 2, 3, 4, 5, 6, 7, 8, true, false, 11) != 47) return 2;
	if (example_mixed(1, 2, 3, 4, 5, 6, 7, 8, true, true, 11) != -1) return 3;
	if (example_mixed(1, 2, 3, 4, 5, 6, 7, 8, false, false, 11) != -1) return 4;
	if (example_floating(1, 2, 3, 4, 5, 6, 7, 8, 9.25, 10.5) != 55.75) return 5;
	if (!example_toggle(false) || example_toggle(true)) return 6;
	puts("ARM64 ELF C archive OK");
	return 42;
}

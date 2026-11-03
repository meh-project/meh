#include <stdio.h>

extern int run_stack_case(int);
int main(void)
{
	for (int scenario = 0; scenario < 5; ++scenario) {
		if (run_stack_case(scenario)) {
			fprintf(stderr, "coroutine stack preservation failed in case %d\n", scenario);
			return 1;
		}
	}
	puts("coroutine stack registers preserved");
	return 0;
}

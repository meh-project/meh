#include <stdint.h>
#include <stdio.h>
#include <unistd.h>

extern int64_t meh_syscall6(uint64_t, uint64_t, uint64_t, uint64_t, uint64_t, uint64_t, uint64_t);

int main(void) {
	int64_t pid = meh_syscall6(20, 0, 0, 0, 0, 0, 0);
	int64_t bad_close = meh_syscall6(6, UINT64_MAX, 0, 0, 0, 0, 0);
	if (pid != getpid() || bad_close != -9) {
		fprintf(stderr, "syscall result normalisation failed: pid=%lld close=%lld\n", (long long)pid, (long long)bad_close);
		return 1;
	}
	puts("Darwin syscall success/error results passed");
	return 0;
}

#include <pthread.h>
#include <stdint.h>
#include <stdio.h>

extern long read_value(void), got_value(void), call_value(void), normal_call(void);
extern long immediate_value(void);
extern long shift_value(void);
extern long sum_eight(long, long, long, long, long, long, long, long);
extern uintptr_t address(void);
extern intptr_t tls_offset(void);
extern long *provider_address(void), *pointer, zero_value[4];
extern const int32_t *relative_address(void);

#define CHECK(test) do { if (!(test)) { fprintf(stderr, "failed: %s\n", #test); return 1; } } while (0)

static long *thread_value(void)
{
	return (long *)((uintptr_t)__builtin_thread_pointer() + (uintptr_t)tls_offset());
}

static void *thread_check(void *argument)
{
	long *slot = thread_value();
	if (*slot != 73) return (void *)(uintptr_t)1;
	*slot = (long)(uintptr_t)argument;
	return *slot == (long)(uintptr_t)argument ? NULL : (void *)(uintptr_t)1;
}

int main(void)
{
	CHECK(read_value() == 61 && got_value() == 61 && call_value() == 79);
	CHECK(immediate_value() == -2147483648L);
	CHECK(shift_value() == -1L);
	CHECK(address() == (uintptr_t)provider_address() + 8);
	CHECK((uintptr_t)pointer == (uintptr_t)provider_address() + 8);
	const int32_t *relative = relative_address();
	CHECK((intptr_t)*relative == (intptr_t)((uintptr_t)provider_address() - (uintptr_t)relative));
	register unsigned long saved __asm__("rbx") = 0x123456789abcdefUL;
	__asm__ volatile("" : "+b"(saved));
	long result = normal_call();
	__asm__ volatile("" : "+b"(saved));
	CHECK(result == 79 && saved == 0x123456789abcdefUL);
	CHECK(sum_eight(1, 2, 3, 4, 5, 6, 7, 8) == 36);
	CHECK(sum_eight(-1, 2, -3, 4, -5, 6, -7, 8) == 4);
	for (int i = 0; i < 4; ++i) CHECK(zero_value[i] == 0);
	zero_value[0] = 17; zero_value[3] = 29;
	CHECK(zero_value[0] + zero_value[3] == 46);
	CHECK(*thread_value() == 73);
	*thread_value() = 91;
	pthread_t threads[2];
	for (uintptr_t i = 0; i < 2; ++i) CHECK(pthread_create(&threads[i], NULL, thread_check, (void *)(i + 101)) == 0);
	for (int i = 0; i < 2; ++i) {
		void *status;
		CHECK(pthread_join(threads[i], &status) == 0 && status == NULL);
	}
	CHECK(*thread_value() == 91);
	*provider_address() = 83;
	CHECK(read_value() == 83 && got_value() == 83);
	puts("amd64 ELF C ABI, data and TLS passed");
	return 0;
}

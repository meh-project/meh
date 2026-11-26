#include <pthread.h>

#define LOCAL_EXEC __attribute__((tls_model("local-exec")))

_Alignas(128) static _Thread_local volatile int initial LOCAL_EXEC = 31;
static _Thread_local volatile unsigned char padding[8192] LOCAL_EXEC = { 1 };
static _Thread_local volatile int zero[3] LOCAL_EXEC;

#if defined(__x86_64__)
__asm__(".pushsection .rodata\n"
	".globl initialThreadOffset\n"
	"initialThreadOffset: .quad initial@TPOFF\n"
	".popsection\n");
extern const long initialThreadOffset;
#endif

static void *worker(void *argument)
{
	int *status = argument;
	if (initial != 31 || padding[0] != 1 || zero[2] != 0) {
		*status = 1;
		return 0;
	}
	initial = 73;
	padding[0] = 2;
	zero[2] = 19;
	return 0;
}

int checkThreadLocalStorage(void)
{
	pthread_t thread;
	int status = 0;
#if defined(__x86_64__)
	if ((char *)&initial != (char *)__builtin_thread_pointer() + initialThreadOffset)
		return 4;
#endif
	if (initial != 31 || padding[0] != 1 || zero[2] != 0)
		return 1;
	initial = 42;
	padding[0] = 3;
	zero[2] = 7;
	if (pthread_create(&thread, 0, worker, &status) != 0 ||
	    pthread_join(thread, 0) != 0)
		return 2;
	if (status || initial != 42 || padding[0] != 3 || zero[2] != 7)
		return 3;
	return 0;
}

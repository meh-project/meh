#include <stddef.h>
#include <stdint.h>
#include <sys/file.h>

static _Alignas(16) unsigned char host_stack[65536];
static struct {
	uintptr_t unused[6];
	unsigned char *stack_pointer;
} worker = {.stack_pointer = host_stack + sizeof(host_stack)};
static struct {
	uintptr_t unused;
	void *worker;
} coroutine = {.worker = &worker};

void *meh_tls_coro_get(void)
{
	return &coroutine;
}

unsigned char *CC_SHA256(const void *data, uint32_t length, unsigned char *digest)
{
	// The digest stub checks the third argument and that the bridge actually
	// uses the worker stack when its caller has an active stack limit.
	uintptr_t frame = (uintptr_t)__builtin_frame_address(0);
	uintptr_t bottom = (uintptr_t)host_stack;
	if (data == NULL || length != 0xfedcba98U || digest == NULL)
		return NULL;
	*digest = frame >= bottom && frame < bottom + sizeof(host_stack);
	return digest;
}

extern unsigned char *call_sha256(const void *, uint32_t, unsigned char *, uintptr_t);
extern int64_t call_flock(int, int);

__asm__(
	".text\n"
	"_call_sha256:\n"
	"pushq %r15\n"
	"movq %rcx, %r15\n"
	"callq _meh_native_sha256_host\n"
	"popq %r15\n"
	"retq\n"
	"_call_flock:\n"
	"pushq %r15\n"
	"xorl %r15d, %r15d\n"
	"callq _meh_native_flock_host\n"
	"popq %r15\n"
	"retq\n"
);

int main(void)
{
	unsigned char digest = 2;
	if (call_sha256("abc", 0xfedcba98U, &digest, 0) != &digest || digest != 0)
		return 1;
	if (call_sha256("abc", 0xfedcba98U, &digest, 1) != &digest || digest != 1)
		return 2;
	if (call_flock(-1, LOCK_EX) != -1)
		return 3;
	return 0;
}

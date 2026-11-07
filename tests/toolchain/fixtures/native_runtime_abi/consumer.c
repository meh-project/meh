#include <stdbool.h>
#include <stdint.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdio.h>
#include <string.h>

// Exercise the private ABI independently of either compiler's call lowering.
extern uintptr_t class_alloc(int64_t) __asm__("_mehfn.classAlloc");
extern void retain(uintptr_t) __asm__("_mehfn.retain");
extern void list_retain(uintptr_t) __asm__("_mehfn.listRetain");
extern void string_retain(uintptr_t) __asm__("_mehfn.strRetain");
extern void release(uintptr_t, uintptr_t) __asm__("_mehfn.release");
extern void list_release(uintptr_t, uintptr_t) __asm__("_mehfn.listRelease");
extern void bytes_storage_release(uintptr_t) __asm__("_mehfn.bytesStorageRelease");
extern uintptr_t string_new(uintptr_t) __asm__("_mehfn.strFromCstring");
extern void string_release(uintptr_t) __asm__("_mehfn.strRelease");
extern int64_t integer(uintptr_t) __asm__("_mehfn.atoi");
extern double floating(uintptr_t) __asm__("_mehfn.atof");
extern void leak_enable(void) __asm__("_mehfn.leakEnable");
extern void leak_report(void) __asm__("_mehfn.leakReport");
extern void builder_dealloc(uintptr_t) __asm__("_BuilderOptions_dealloc");
extern void embedded_dealloc(uintptr_t) __asm__("_RuntimeEmbeddedFile_dealloc");
extern void match_dealloc(uintptr_t) __asm__("_RxMatch_dealloc");
extern void cleanup_dealloc(uintptr_t) __asm__("_CoroCancellationCleanupJob_dealloc");
extern uintptr_t bytes_reserve(int64_t) __asm__("_mehfn.bytesReserve");
extern void bytes_release(uintptr_t) __asm__("_mehfn.bytesRelease");
extern void environment_init(void) __asm__("_mehfn.runtimeEnvEnsureState");

struct builder {
	uint32_t references;
	uintptr_t strings[7];
	bool quote;
};
struct embedded {
	uint32_t references;
	uintptr_t path, data;
	int64_t size, codec;
	uint64_t checksum;
	uintptr_t decoded;
	int64_t state;
};
struct match { uint32_t references; int64_t finish; uintptr_t captures; };
struct cleanup { uint32_t references; uintptr_t target; };
_Static_assert(sizeof(struct builder) == 72, "BuilderOptions ABI");
_Static_assert(sizeof(struct embedded) == 64, "RuntimeEmbeddedFile ABI");
_Static_assert(sizeof(struct match) == 24, "RxMatch ABI");
_Static_assert(sizeof(struct cleanup) == 16, "CoroCancellationCleanupJob ABI");

static uintptr_t allocate(size_t size)
{
	uintptr_t object = class_alloc(size);
	memset((char *)object + 4, 0, size - 4);
	return object;
}

static int destroy(uintptr_t object, void (*dealloc)(uintptr_t))
{
	if (*(uint32_t *)object != 1) return 1;
	retain(object);
	if (*(uint32_t *)object != 2) return 2;
	release(object, (uintptr_t)dealloc);
	if (*(uint32_t *)object != 1) return 3;
	release(object, (uintptr_t)dealloc);
	return 0;
}

// Supply valid Boolean value bits with every higher bit set. This assembly
// boundary is independent of both compilers' argument marshalling.
__attribute__((naked)) static uintptr_t builder_with_padding(uintptr_t out, uintptr_t values, uintptr_t empty, bool quote)
{
	__asm__ volatile(
		"sub sp, sp, #64\n"
		"stp x29, x30, [sp, #48]\n"
		"add x29, sp, #48\n"
		"str x2, [sp]\n"
		"mov x9, #-2\n"
		"orr x9, x9, x3\n"
		"str x9, [sp, #8]\n"
		"mov x3, x2\n"
		"mov x4, x2\n"
		"mov x5, x2\n"
		"mov x6, x2\n"
		"mov x7, x2\n"
		"bl _mehfn.BuilderValues\n"
		"ldp x29, x30, [sp, #48]\n"
		"add sp, sp, #64\n"
		"ret\n"
	);
}

__attribute__((naked)) static uintptr_t env_with_padding(uintptr_t key, bool fallback)
{
	__asm__ volatile(
		"stp x29, x30, [sp, #-16]!\n"
		"mov x29, sp\n"
		"mov x9, #-2\n"
		"orr x1, x9, x1\n"
		"bl _mehfn.envbool\n"
		"ldp x29, x30, [sp], #16\n"
		"ret\n"
	);
}

static int check_boolean_padding(void)
{
	struct string { uint32_t refs; uintptr_t data; int64_t cap, len; };
	struct list { uint32_t refs; int64_t len, cap; uintptr_t data; };
	struct box { uint32_t refs; uintptr_t release, reserved, payload; };
	_Static_assert(sizeof(struct string) == 32 && sizeof(struct list) == 32 && sizeof(struct box) == 32, "runtime value layouts");
	struct string empty = {2147483647, (uintptr_t)"", 0, 0};
	struct string text = {2147483647, (uintptr_t)"x", 1, 1};
	struct string tag = {2147483647, (uintptr_t)"list:string", 11, 11};
	uintptr_t children[] = {(uintptr_t)&text};
	// Synthetic input headers stay alive across the two consuming calls.
	struct list child = {1000, 1, 1, (uintptr_t)children};
	struct box box = {1000, 0, 0, (uintptr_t)&child};
	uintptr_t table[] = {0, (uintptr_t)&tag};
	uintptr_t pair[] = {(uintptr_t)&box, (uintptr_t)table};
	uintptr_t items[] = {(uintptr_t)pair};
	struct list values = {1000, 1, 1, (uintptr_t)items};
	for (int quote = 0; quote < 2; ++quote) {
		// An empty environment key is absent, so envbool returns its fallback.
		if ((env_with_padding((uintptr_t)&empty, quote) & 1) != (uintptr_t)quote) {
			fprintf(stderr, "runtime register Boolean %d changed by padding\n", quote);
			return 1;
		}
		uintptr_t out = bytes_reserve(32);
		retain(out);
		uintptr_t error = builder_with_padding(out, (uintptr_t)&values, (uintptr_t)&empty, quote);
		struct list *result = (void *)out;
		const char *want = quote ? "\"x\"" : "x";
		if (error || result->refs != 1 || result->len != (int64_t)strlen(want) || memcmp((void *)result->data, want, strlen(want))) {
			fprintf(stderr, "runtime Boolean %d: error %p, references %u, length %lld\n", quote, (void *)error, result->refs, (long long)result->len);
			return 1;
		}
		bytes_release(out);
	}
	return 0;
}

struct reference_work {
	void (*retain)(uintptr_t);
	uintptr_t value, immortal;
};

static void *retain_worker(void *argument)
{
	__asm__ volatile("mov x28, xzr" ::: "x28");
	const struct reference_work *work = argument;
	for (int i = 0; i < 10000; ++i) {
		work->retain(0);
		work->retain(work->immortal);
		work->retain(work->value);
	}
	return NULL;
}

static int reference_counters(void)
{
	void (*retainers[])(uintptr_t) = {retain, list_retain, string_retain};
	for (unsigned kind = 0; kind < sizeof(retainers) / sizeof(retainers[0]); ++kind) {
		uint32_t value = 1, immortal = UINT32_C(2147483647);
		struct reference_work work = {retainers[kind], (uintptr_t)&value, (uintptr_t)&immortal};
		pthread_t threads[4];
		int started = 0, failed = 0;
		for (; started < 4; ++started) {
			if (pthread_create(&threads[started], NULL, retain_worker, &work)) break;
		}
		for (int i = 0; i < started; ++i) failed |= pthread_join(threads[i], NULL) != 0;
		if (started != 4 || failed || value != 40001 || immortal != UINT32_C(2147483647)) {
			fprintf(stderr, "runtime retain %u: threads %d, references %u, immortal %u\n", kind, started, value, immortal);
			return 1;
		}
	}
	return 0;
}

static atomic_uint destructions;
static atomic_uintptr_t destroyed;

static void count_destruction(uintptr_t value)
{
	++destructions;
	destroyed = value;
}

static void release_object(uintptr_t value) { release(value, (uintptr_t)count_destruction); }
static void release_list(uintptr_t value) { list_release(value, 0); }

struct release_work {
	void (*release)(uintptr_t);
	uintptr_t value, immortal;
};

static void *release_worker(void *argument)
{
	__asm__ volatile("mov x28, xzr" ::: "x28");
	const struct release_work *work = argument;
	for (int i = 0; i < 10000; ++i) {
		work->release(0);
		if (work->immortal) work->release(work->immortal);
		work->release(work->value);
	}
	return NULL;
}

static int release_counters(void)
{
	struct { void (*release)(uintptr_t); bool immortal; } cases[] = {
		{release_object, true}, {release_list, true}, {string_release, true},
		{bytes_release, false}, {bytes_storage_release, false}
	};
	for (unsigned kind = 0; kind < sizeof(cases) / sizeof(cases[0]); ++kind) {
		// Keep one parent reference: synthetic headers must never be freed.
		uint32_t value = 40001, immortal = UINT32_C(2147483647);
		struct release_work work = {cases[kind].release, (uintptr_t)&value,
			cases[kind].immortal ? (uintptr_t)&immortal : 0};
		pthread_t threads[4];
		int started = 0, failed = 0;
		for (; started < 4; ++started) {
			if (pthread_create(&threads[started], NULL, release_worker, &work)) break;
		}
		for (int i = 0; i < started; ++i) failed |= pthread_join(threads[i], NULL) != 0;
		if (started != 4 || failed || value != 1 || immortal != UINT32_C(2147483647) || destructions) {
			fprintf(stderr, "runtime release %u: threads %d, references %u, immortal %u, destructions %u\n",
				kind, started, value, immortal, destructions);
			return 1;
		}
		if (kind == 0) {
			release_object((uintptr_t)&value);
			if (value || destructions != 1 || destroyed != (uintptr_t)&value) return 1;
			destructions = 0;
		}
	}
	return 0;
}

int main(void)
{
	// Meh reserves x28 for coroutine context. A foreign entry has no context.
	__asm__ volatile("mov x28, xzr" ::: "x28");
	if (reference_counters()) return 10;
	if (release_counters()) return 11;
	// Initialise process-lifetime environment roots before tracking test objects.
	environment_init();
	leak_enable();
	uintptr_t number = string_new((uintptr_t)"-123");
	if (integer(number) != -123 || floating(number) != -123.0) return 4;
	string_release(number);
	for (int iteration = 0; iteration < 100; ++iteration) {
		struct builder *builder = (void *)allocate(sizeof(*builder));
		for (int i = 0; i < 7; ++i) builder->strings[i] = string_new((uintptr_t)"owned");
		if (destroy((uintptr_t)builder, builder_dealloc)) return 5;
		struct embedded *file = (void *)allocate(sizeof(*file));
		file->path = string_new((uintptr_t)"fixture");
		if (destroy((uintptr_t)file, embedded_dealloc)) return 6;
		if (destroy(allocate(sizeof(struct match)), match_dealloc)) return 7;
		if (destroy(allocate(sizeof(struct cleanup)), cleanup_dealloc)) return 8;
	}
	if (check_boolean_padding()) return 9;
	leak_report();
	puts("runtime private ABI ok");
	return 0;
}

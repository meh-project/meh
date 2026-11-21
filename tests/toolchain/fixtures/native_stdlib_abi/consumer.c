#include <dlfcn.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static void *symbol(void *image, const char *name)
{
	void *address = dlsym(image, name);
	if (!address) { fprintf(stderr, "missing %s: %s\n", name, dlerror()); exit(50); }
	return address;
}

struct builder { uint32_t references; uintptr_t data, strings[7]; bool quote; };
_Static_assert(sizeof(struct builder) == 80, "strings.Builder ABI");

struct token {
	uint32_t references;
	int64_t kind;
	uintptr_t text;
	int64_t line, column, offset;
};
_Static_assert(sizeof(struct token) == 48, "text.Token ABI");

int main(int argc, char **argv)
{
	if (argc != 4) return 1;
	__asm__ volatile("mov x28, xzr" ::: "x28");
	void *runtime = dlopen(argv[1], RTLD_NOW | RTLD_LOCAL);
	if (!runtime) { fprintf(stderr, "%s\n", dlerror()); return 2; }
	void *library = dlopen(argv[2], RTLD_NOW | RTLD_LOCAL);
	if (!library) { fprintf(stderr, "%s\n", dlerror()); return 3; }
	const char *shared[] = {"var.leakEnabled", "var.allocCursor", "var.coroArenaLock", "var.coroWorkerTotal", "var.programDone", "var.runtimeEnvp", "var.runtimeEnvOverrides", "var.runtimeEnvRemoved", "var.runtimeEnvStateReady", "mehfn.classAlloc", "mehfn.strRelease"};
	for (size_t i = 0; i < sizeof(shared) / sizeof(shared[0]); ++i) {
		if (symbol(runtime, shared[i]) != symbol(library, shared[i])) {
			fprintf(stderr, "duplicate runtime ownership: %s\n", shared[i]); return 4;
		}
	}
	void (*enable)(void) = symbol(runtime, "mehfn.leakEnable");
	void (*report)(void) = symbol(runtime, "mehfn.leakReport");
	uintptr_t (*new_string)(uintptr_t) = symbol(runtime, "mehfn.strFromCstring");
	void (*drop_string)(uintptr_t) = symbol(runtime, "mehfn.strRelease");
	void (*retain)(uintptr_t) = symbol(runtime, "mehfn.retain");
	void (*release)(uintptr_t, uintptr_t) = symbol(runtime, "mehfn.release");
	uintptr_t (*allocate)(int64_t) = symbol(runtime, "mehfn.classAlloc");
	uintptr_t (*upper)(uintptr_t) = symbol(library, "mehfn.strings.ToUpper");
	enable();
	for (int iteration = 0; iteration < 100; ++iteration) {
		uintptr_t source = new_string((uintptr_t)"hello");
		retain(source);
		uintptr_t result = upper(source);
		if (*(uint32_t *)source != 1 || *(int64_t *)(result + 24) != 5 || memcmp(*(void **)(result + 8), "HELLO", 5)) return 5;
		drop_string(source); drop_string(result);
	}
	if (strcmp(argv[3], "methods") == 0) {
		void (*init)(uintptr_t, int64_t, uintptr_t, int64_t, int64_t, int64_t) = symbol(library, "text.Token_init");
		void *dealloc = symbol(library, "text.Token_dealloc");
		for (int iteration = 0; iteration < 100; ++iteration) {
			struct token *token = (void *)allocate(sizeof(*token));
			memset((char *)token + 4, 0, sizeof(*token) - 4);
			retain((uintptr_t)token);
			init((uintptr_t)token, 7, new_string((uintptr_t)"owned"), 2, 3, 4);
			if (token->references != 1 || token->kind != 7 || token->line != 2 || token->column != 3 || token->offset != 4 || *(uint32_t *)token->text != 1) return 6;
			release((uintptr_t)token, (uintptr_t)dealloc);
		}
	}
	if (strcmp(argv[3], "methods") == 0) {
		void (*init)(uintptr_t) = symbol(library, "Builder_init");
		uintptr_t (*append)(uintptr_t, uintptr_t) = symbol(library, "Builder_Append");
		uintptr_t (*snapshot)(uintptr_t) = symbol(library, "Builder_String");
		uintptr_t (*quote)(uintptr_t, bool) = symbol(library, "Builder_QuoteStrings");
		void *dealloc = symbol(library, "Builder_dealloc");
		for (int iteration = 0; iteration < 100; ++iteration) {
			struct builder *builder = (void *)allocate(sizeof(*builder));
			memset((char *)builder + 4, 0, sizeof(*builder) - 4);
			retain((uintptr_t)builder); init((uintptr_t)builder);
			if (builder->references != 1) return 7;
			retain((uintptr_t)builder);
			if (append((uintptr_t)builder, new_string((uintptr_t)"abc")) || builder->references != 1) return 8;
			retain((uintptr_t)builder);
			uintptr_t text = snapshot((uintptr_t)builder);
			if (builder->references != 1 || *(int64_t *)(text + 24) != 3 || memcmp(*(void **)(text + 8), "abc", 3)) return 9;
			drop_string(text);
			retain((uintptr_t)builder);
			uintptr_t result = quote((uintptr_t)builder, false);
			if (result != (uintptr_t)builder || builder->references != 2 || builder->quote) return 10;
			release(result, (uintptr_t)dealloc);
			release((uintptr_t)builder, (uintptr_t)dealloc);
		}
	}
	report();
	puts("stdlib ownership ABI ok");
	return 0;
}

#include "../mehscript.h"

#include <stdint.h>
#include <string.h>
#include <pthread.h>

#if defined(__APPLE__)
#define MEH_RUN_SYMBOL "_mehscript.MehscriptRunRaw"
#define MEH_RUN_EX_SYMBOL "_mehscript.MehscriptRunExRaw"
#define MEH_FREE_SYMBOL "_mehscript.MehscriptFreeRaw"
#define MEH_ENV_SYMBOL "_mehscript.MehscriptSetEnvironment"
#define MEH_INIT_SYMBOL "_meh.library.init"
#else
#define MEH_RUN_SYMBOL "mehscript.MehscriptRunRaw"
#define MEH_RUN_EX_SYMBOL "mehscript.MehscriptRunExRaw"
#define MEH_FREE_SYMBOL "mehscript.MehscriptFreeRaw"
#define MEH_ENV_SYMBOL "mehscript.MehscriptSetEnvironment"
#define MEH_INIT_SYMBOL "meh.library.init"
#endif

extern char **environ;
extern int64_t mehscript_meh_run(uint64_t, uint64_t, uint64_t)
	__asm__(MEH_RUN_SYMBOL);
extern int64_t mehscript_meh_run_ex(uint64_t, uint64_t, uint64_t, int64_t,
	uint64_t) __asm__(MEH_RUN_EX_SYMBOL);
extern void mehscript_meh_free(uint64_t, uint64_t) __asm__(MEH_FREE_SYMBOL);
extern void mehscript_meh_set_environment(uint64_t) __asm__(MEH_ENV_SYMBOL);
extern void mehscript_meh_init(void) __asm__(MEH_INIT_SYMBOL);

static pthread_once_t mehscript_once = PTHREAD_ONCE_INIT;

static void mehscript_initialise(void) {
	mehscript_meh_init();
}

int mehscript_run(const char *path, const char *stdlib, mehscript_result *result) {
	const char *selected_stdlib = stdlib == NULL ? "" : stdlib;
	if (result == NULL) {
		return MEHSCRIPT_INVALID_ARGUMENT;
	}
	memset(result, 0, sizeof(*result));
	if (path == NULL) {
		return MEHSCRIPT_INVALID_ARGUMENT;
	}
	if (pthread_once(&mehscript_once, mehscript_initialise) != 0) {
		return MEHSCRIPT_INVALID_ARGUMENT;
	}
	mehscript_meh_set_environment((uint64_t)(uintptr_t)environ);
	return (int)mehscript_meh_run((uint64_t)(uintptr_t)path,
		(uint64_t)(uintptr_t)selected_stdlib, (uint64_t)(uintptr_t)result);
}

void mehscript_result_free(mehscript_result *result) {
	if (result == NULL) {
		return;
	}
	mehscript_meh_free((uint64_t)(uintptr_t)result->output_owner,
		(uint64_t)(uintptr_t)result->error_owner);
	memset(result, 0, sizeof(*result));
}

int mehscript_run_ex(const char *path, const mehscript_options *options,
	mehscript_result_ex *result) {
	const char *stdlib = "";
	const char *const *argv = NULL;
	int argc = 0;

	if (result == NULL) {
		return MEHSCRIPT_INVALID_ARGUMENT;
	}
	memset(result, 0, sizeof(*result));
	if (path == NULL) {
		return MEHSCRIPT_INVALID_ARGUMENT;
	}
	if (options != NULL) {
		stdlib = options->stdlib == NULL ? "" : options->stdlib;
		argv = options->argv;
		argc = options->argc;
		if (argc < 0 || (argc > 0 && argv == NULL)) {
			return MEHSCRIPT_INVALID_ARGUMENT;
		}
	}
	if (pthread_once(&mehscript_once, mehscript_initialise) != 0) {
		return MEHSCRIPT_INVALID_ARGUMENT;
	}
	mehscript_meh_set_environment((uint64_t)(uintptr_t)environ);
	return (int)mehscript_meh_run_ex((uint64_t)(uintptr_t)path,
		(uint64_t)(uintptr_t)stdlib, (uint64_t)(uintptr_t)argv, argc,
		(uint64_t)(uintptr_t)result);
}

void mehscript_result_ex_free(mehscript_result_ex *result) {
	if (result == NULL) {
		return;
	}
	mehscript_meh_free((uint64_t)(uintptr_t)result->output_owner,
		(uint64_t)(uintptr_t)result->error_owner);
	memset(result, 0, sizeof(*result));
}

#ifndef MEHSCRIPT_H
#define MEHSCRIPT_H

#ifdef __cplusplus
extern "C" {
#endif

#define MEHSCRIPT_ABI_VERSION 2
#define MEHSCRIPT_OK 0
#define MEHSCRIPT_INVALID_ARGUMENT 1

typedef struct mehscript_result {
	const char *output;
	const char *error;
	void *output_owner;
	void *error_owner;
} mehscript_result;

typedef struct mehscript_options {
	const char *stdlib;
	const char *const *argv;
	int argc;
} mehscript_options;

typedef struct mehscript_result_ex {
	const char *output;
	const char *error;
	void *output_owner;
	void *error_owner;
	int exit_status;
} mehscript_result_ex;

// mehscript_run analyses and executes path on the host. stdlib may be NULL to
// use the library's normal standard-library discovery. A zero return means the
// result was populated; script failures are reported in result.error.
int mehscript_run(const char *path, const char *stdlib, mehscript_result *result);

// mehscript_result_free releases a populated result and clears its fields.
void mehscript_result_free(mehscript_result *result);

// mehscript_run_ex accepts an optional standard-library directory and the
// script's argv (which excludes path). Script exit is reported separately.
int mehscript_run_ex(const char *path, const mehscript_options *options,
	mehscript_result_ex *result);
void mehscript_result_ex_free(mehscript_result_ex *result);

#ifdef __cplusplus
}
#endif

#endif

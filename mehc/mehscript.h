#ifndef MEHSCRIPT_H
#define MEHSCRIPT_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define MEHSCRIPT_ABI_VERSION 3
#define MEHSCRIPT_OK 0
#define MEHSCRIPT_INVALID_ARGUMENT 1

typedef struct mehscript_engine mehscript_engine;
typedef struct mehscript_ctx mehscript_ctx;

typedef int (*mehscript_cfunc)(mehscript_ctx *ctx, void *userdata);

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

// --- Persistent embeddable engine lifecycle (exported by libmeh_script) ---

mehscript_engine *mehscript_new(void);
void mehscript_free(mehscript_engine *eng);

int mehscript_set_stdlib(mehscript_engine *eng, const char *stdlib);
int mehscript_set_workdir(mehscript_engine *eng, const char *dir);
int mehscript_set_args(mehscript_engine *eng, const char *const *argv, int64_t argc);

// mehscript_load_plugin loads a native Meh --shared-script plugin (.dylib/.so/.dll)
// and registers its modules with the script runtime.
int mehscript_load_plugin(mehscript_engine *eng, const char *path);
const char *mehscript_last_error(mehscript_engine *eng);

// mehscript_eval analyses and executes in-memory Meh source on eng.
// Caller releases out with mehscript_result_ex_free(out).
int mehscript_eval(mehscript_engine *eng, const char *src, size_t len,
	mehscript_result_ex *out);

// mehscript_eval_file loads, analyses, and executes path on eng.
// Caller releases out with mehscript_result_ex_free(out).
int mehscript_eval_file(mehscript_engine *eng, const char *path,
	mehscript_result_ex *out);

// --- Callback context (CallCtx) argument readers & return setters ---

int64_t mehscript_arg_count(mehscript_ctx *ctx);
const char *mehscript_arg_str(mehscript_ctx *ctx, int64_t idx);
int64_t mehscript_arg_int(mehscript_ctx *ctx, int64_t idx);
double mehscript_arg_float(mehscript_ctx *ctx, int64_t idx);
int mehscript_arg_bool(mehscript_ctx *ctx, int64_t idx);
const void *mehscript_arg_bytes(mehscript_ctx *ctx, int64_t idx, size_t *out_len);

void mehscript_ret_nil(mehscript_ctx *ctx);
void mehscript_ret_str(mehscript_ctx *ctx, const char *s);
void mehscript_ret_str_len(mehscript_ctx *ctx, const char *s, size_t len);
void mehscript_ret_int(mehscript_ctx *ctx, int64_t v);
void mehscript_ret_float(mehscript_ctx *ctx, double v);
void mehscript_ret_bool(mehscript_ctx *ctx, int64_t v);
void mehscript_ret_bytes(mehscript_ctx *ctx, const void *data, size_t len);
void mehscript_ret_err(mehscript_ctx *ctx, const char *msg);

// Internal trampoline bridge used by mehscript_register_fn / mehscript_register_fn_sig.
int mehscript_register_cfunc_trampoline(mehscript_engine *eng, const char *mod,
	const char *name, const char *params, const char *results,
	void (*trampoline)(void *), void *fn, void *userdata);
void *mehscript_ctx_fn(mehscript_ctx *ctx);
void *mehscript_ctx_userdata(mehscript_ctx *ctx);
void mehscript_ctx_set_status(mehscript_ctx *ctx, int64_t status);

static void _mehscript_invoke_cfunc(void *raw_ctx) {
	mehscript_ctx *ctx = (mehscript_ctx *)raw_ctx;
	mehscript_cfunc fn = (mehscript_cfunc)mehscript_ctx_fn(ctx);
	void *userdata = mehscript_ctx_userdata(ctx);
	int rc = fn != NULL ? fn(ctx, userdata) : MEHSCRIPT_INVALID_ARGUMENT;
	mehscript_ctx_set_status(ctx, (int64_t)rc);
}

// mehscript_register_fn registers a C host callback on virtual module mod under
// name with a variadic (...any) -> any signature.
static inline int mehscript_register_fn(mehscript_engine *eng, const char *mod,
	const char *name, mehscript_cfunc fn, void *userdata) {
	return mehscript_register_cfunc_trampoline(eng, mod, name, NULL, NULL,
		_mehscript_invoke_cfunc, (void *)fn, userdata);
}

// mehscript_register_fn_sig registers a C host callback with explicit Meh
// space-separated parameter and result type lists (e.g. "int64 int64", "int64").
static inline int mehscript_register_fn_sig(mehscript_engine *eng, const char *mod,
	const char *name, const char *params, const char *results,
	mehscript_cfunc fn, void *userdata) {
	return mehscript_register_cfunc_trampoline(eng, mod, name, params, results,
		_mehscript_invoke_cfunc, (void *)fn, userdata);
}

// --- One-shot convenience helpers (wrappers over new + eval_file + free) ---

int mehscript_run(const char *path, const char *stdlib, mehscript_result *result);
void mehscript_result_free(mehscript_result *result);

int mehscript_run_ex(const char *path, const mehscript_options *options,
	mehscript_result_ex *result);
void mehscript_result_ex_free(mehscript_result_ex *result);

#ifdef __cplusplus
}
#endif

#endif

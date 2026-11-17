#define _POSIX_C_SOURCE 200809L
#include <errno.h>
#include <stddef.h>
#include <stdint.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/wait.h>
#include <sys/resource.h>
#include <unistd.h>
extern int64_t Run(void) __asm__("formatprobe.Run");
extern int64_t GlobalTuples(void) __asm__("formatprobe.GlobalTuples");
extern int64_t ReferenceGlobalTuples(void) __asm__("mehfn.GlobalTuples");
extern int64_t CallableTuples(void) __asm__("formatprobe.CallableTuples");
extern int64_t ReferenceCallableTuples(void) __asm__("mehfn.CallableTuples");
extern int64_t TupleWidths(void) __asm__("formatprobe.TupleWidths");
extern int64_t ReferenceTupleWidths(void) __asm__("mehfn.TupleWidths");
extern int64_t TupleObjectMark(void) __asm__("formatprobe.TupleObjectMark");
extern int64_t ReferenceTupleObjectMark(void) __asm__("mehfn.TupleObjectMark");
static int64_t (*tuple_read_mark)(void);
static unsigned tuple_observations;
void TupleObserveReplacement(void) {
  if (!tuple_read_mark || tuple_read_mark() != 2)
    abort();
  ++tuple_observations;
}
extern int64_t MetadataCheck(void) __asm__("formatprobe.MetadataCheck");
extern int64_t BuildValuesCheck(void) __asm__("formatprobe.BuildValuesCheck");
extern int64_t ReferenceMetadataCheck(void) __asm__("mehfn.MetadataCheck");
extern _Bool
MetadataShadowCheck(void) __asm__("formatprobe.MetadataShadowCheck");
extern _Bool
ReferenceMetadataShadowCheck(void) __asm__("mehfn.MetadataShadowCheck");
struct metadata_text {
  int32_t references;
  const unsigned char *data;
  uint64_t capacity, length;
};
extern const struct metadata_text *
MetadataVersion(void) __asm__("formatprobe.MetadataVersion");
extern const struct metadata_text *
ReferenceMetadataVersion(void) __asm__("mehfn.MetadataVersion");
static void metadata_controls(void) {
  if (MetadataCheck() || ReferenceMetadataCheck() || !MetadataShadowCheck() ||
      !ReferenceMetadataShadowCheck())
    abort();
  const struct metadata_text *native = MetadataVersion(),
                             *reference = ReferenceMetadataVersion();
  if (!native || !reference || native->references != INT32_MAX ||
      reference->references != INT32_MAX || !native->length ||
      native->length != reference->length ||
      memcmp(native->data, reference->data, native->length))
    abort();
}
extern void ExitStatus(int64_t) __asm__("formatprobe.ProcessExitStatus");
extern void ExitUnsigned(int64_t) __asm__("formatprobe.ProcessExitUnsigned");
extern void
ExitExpression(int64_t) __asm__("formatprobe.ProcessExitExpression");
extern void ExitEffect(int64_t) __asm__("formatprobe.ProcessExitEffect");
extern int64_t ExitShadow(void) __asm__("formatprobe.ProcessExitShadow");
extern void ReferenceExitStatus(int64_t) __asm__("mehfn.ProcessExitStatus");
extern void ReferenceExitUnsigned(int64_t) __asm__("mehfn.ProcessExitUnsigned");
extern void
ReferenceExitExpression(int64_t) __asm__("mehfn.ProcessExitExpression");
extern void ReferenceExitEffect(int64_t) __asm__("mehfn.ProcessExitEffect");
extern int64_t ReferenceExitShadow(void) __asm__("mehfn.ProcessExitShadow");
static void process_control(void (*action)(int64_t), int64_t value,
                            unsigned status, const char *expected,
                            int descriptor, int expected_signal, _Bool prefix) {
  int pipefd[2];
  if (pipe(pipefd) != 0 || fflush(NULL) != 0)
    abort();
  pid_t child = fork();
  if (child < 0)
    abort();
  if (child == 0) {
    if (expected_signal) {
      const struct rlimit limit = {0, 0};
      if (setrlimit(RLIMIT_CORE, &limit) != 0)
        _exit(223);
    }
    close(pipefd[0]);
    if (dup2(pipefd[1], descriptor) < 0)
      _exit(221);
    close(pipefd[1]);
    action(value);
    _exit(222);
  }
  close(pipefd[1]);
  unsigned char output[4096];
  size_t count = 0;
  for (;;) {
    ssize_t size = read(pipefd[0], output + count, sizeof output - count);
    if (size < 0 && errno == EINTR)
      continue;
    if (size < 0)
      abort();
    if (size == 0)
      break;
    count += (size_t)size;
    if (count == sizeof output)
      abort();
  }
  close(pipefd[0]);
  int result;
  pid_t waited;
  do {
    waited = waitpid(child, &result, 0);
  } while (waited < 0 && errno == EINTR);
  if (waited != child)
    abort();
  _Bool valid = expected_signal ? WIFSIGNALED(result) && WTERMSIG(result) == expected_signal
                                : WIFEXITED(result) && (unsigned)WEXITSTATUS(result) == status;
  size_t size = strlen(expected);
  if (!valid || (prefix ? count < size : count != size) ||
      memcmp(output, expected, size))
    abort();
}
static void process_exit(void (*action)(int64_t), int64_t value,
                         unsigned status, const char *expected) {
  process_control(action, value, status, expected, 1, 0, 0);
}
static void exit_controls(void) {
  const int64_t values[] = {0, 37, -1, 257, INT64_MIN + 42, INT64_MAX};
  for (unsigned i = 0; i < sizeof values / sizeof values[0]; ++i) {
    unsigned code = (uint8_t)values[i];
    process_exit(ExitStatus, values[i], code, "entered\n");
    process_exit(ReferenceExitStatus, values[i], code, "entered\n");
    process_exit(ExitUnsigned, values[i], code, "");
    process_exit(ReferenceExitUnsigned, values[i], code, "");
  }
  process_exit(ExitExpression, 127, 128, "");
  process_exit(ReferenceExitExpression, 127, 128, "");
  process_exit(ExitEffect, 73, 73, "argument\n");
  process_exit(ReferenceExitEffect, 73, 73, "argument\n");
  if (ExitShadow() != 41 || ReferenceExitShadow() != 41)
    abort();
}
static void check(FILE *file, const unsigned char *expected, size_t size) {
  unsigned char bytes[1024];
  if (fseek(file, 0, SEEK_SET) != 0)
    abort();
  size_t count = fread(bytes, 1, sizeof bytes, file);
  if (ferror(file) || count != size || memcmp(bytes, expected, size)) {
    fprintf(stderr, "format output mismatch: got %zu bytes, expected %zu\n",
            count, size);
    if (count)
      fwrite(bytes, 1, count, stderr);
    abort();
  }
}
extern int64_t
TupleBranchReturns(void) __asm__("formatprobe.TupleBranchReturns");
extern int64_t
ReferenceTupleBranchReturns(void) __asm__("mehfn.TupleBranchReturns");
extern int64_t TupleInterfaceIO(void) __asm__("formatprobe.TupleInterfaceIO");
extern int64_t
ReferenceTupleInterfaceIO(void) __asm__("mehfn.TupleInterfaceIO");
extern int64_t
ByteSetLengthControl(void) __asm__("formatprobe.ByteSetLengthControl");
extern int64_t
ReferenceByteSetLengthControl(void) __asm__("mehfn.ByteSetLengthControl");
extern const struct metadata_text *
RuntimeProgramName(void) __asm__("formatprobe.RuntimeProgramName");
extern const struct metadata_text *
ReferenceRuntimeProgramName(void) __asm__("mehfn.RuntimeProgramName");
extern void RuntimeProgramArgs(int64_t,
                               uintptr_t) __asm__("mehfn.runtimeSetArgs");
extern void RuntimeProgramTextDrop(uintptr_t) __asm__("mehfn.strRelease");
extern int64_t
RuntimeProgramNameLength(void) __asm__("formatprobe.RuntimeProgramNameLength");
extern int64_t ReferenceRuntimeProgramNameLength(void) __asm__(
    "mehfn.RuntimeProgramNameLength");
static void program_name_controls(void) {
  const char *args[] = {"native-program-name", NULL};
  const struct metadata_text *(*getters[])(void) = {
      RuntimeProgramName, ReferenceRuntimeProgramName};
  int64_t (*lengths[])(void) = {RuntimeProgramNameLength,
                                ReferenceRuntimeProgramNameLength};
  for (unsigned i = 0; i < 2; ++i) {
    RuntimeProgramArgs(1, (uintptr_t)args);
    if (lengths[i]() != 19)
      abort();
    const struct metadata_text *name = getters[i]();
    if (!name || name->length != 19 || memcmp(name->data, args[0], 19))
      abort();
    RuntimeProgramTextDrop((uintptr_t)name);
    RuntimeProgramArgs(0, 0);
    if (lengths[i]() != 0)
      abort();
    name = getters[i]();
    if (!name || name->length)
      abort();
    RuntimeProgramTextDrop((uintptr_t)name);
  }
}
extern int64_t
ResultMatchControls(void) __asm__("formatprobe.ResultMatchControls");
extern int64_t
ReferenceResultMatchControls(void) __asm__("mehfn.ResultMatchControls");
extern int64_t
ResultMatchCollections(void) __asm__("formatprobe.ResultMatchCollections");
extern int64_t
ReferenceResultMatchCollections(void) __asm__("mehfn.ResultMatchCollections");
extern int64_t ResultMatchEach(void) __asm__("formatprobe.ResultMatchEach");
extern int64_t ReferenceResultMatchEach(void) __asm__("mehfn.ResultMatchEach");
void ResultMatchInspect(const void *value, int64_t references) {
  /* Counts include the temporary hold used while C borrows its argument. */
  if (!value || *(const int32_t *)value != references) {
    fprintf(stderr, "result match references: expected %lld, got %lld\n",
            (long long)references,
            (long long)(value ? *(const int32_t *)value : -1));
    abort();
  }
}
struct result_match_foreign {
  int64_t value;
  const char *problem;
};
void ResultMatchForeign(_Bool ok, struct result_match_foreign *result) {
  *result =
      (struct result_match_foreign){ok ? 41 : -7, ok ? NULL : "foreign bad"};
}
extern int64_t
ResultMatchEachNative(void) __asm__("formatprobe.ResultMatchEachNative");
static unsigned result_match_each_observations;
void ResultMatchEachObserve(int64_t item, int64_t before, int64_t now,
                            int64_t mark) {
  ++result_match_each_observations;
  if (item != (int64_t)result_match_each_observations ||
      now != before + (item % 2 ? 1 : 0) || mark != (item % 2 ? 11 : 23))
    abort();
}
static void interface_controls(void);
static void tuple_interface_controls(void);
static void managed_map_controls(void);
static void runtime_intrinsic_controls(void);
static void runtime_environment_controls(void);
static void scalar_matches_controls(void);
static void scalar_union_controls(void);
static void callable_result_controls(void);
static void float_global_controls(void);
static void string_matches_controls(void);
static void buffer_controls(void);
static void any_value_controls(void);
static void pair_list_controls(void);
static void raw_owned_controls(void);
static void runtime_handle_controls(void);
static void owned_set_controls(void);
static void map_any_controls(void);
static void embedded_controls(void);
static void descriptor_controls(void);
static void profiler_controls(void);
int64_t NativeEntry(void) {
  if (TupleBranchReturns() || ReferenceTupleBranchReturns() ||
      TupleInterfaceIO() || ReferenceTupleInterfaceIO())
    abort();
  if (ByteSetLengthControl() || ReferenceByteSetLengthControl())
    abort();
  program_name_controls();
  runtime_intrinsic_controls();
  runtime_environment_controls();
  scalar_matches_controls();
  scalar_union_controls();
  callable_result_controls();
  float_global_controls();
  string_matches_controls();
  buffer_controls();
  any_value_controls();
  pair_list_controls();
  raw_owned_controls();
  runtime_handle_controls();
  owned_set_controls();
  map_any_controls();
  embedded_controls();
  descriptor_controls();
  profiler_controls();
  int64_t (*matches[])(void) = {
      ResultMatchControls,    ReferenceResultMatchControls,
      ResultMatchCollections, ReferenceResultMatchCollections,
      ResultMatchEach,        ReferenceResultMatchEach};
  for (unsigned i = 0; i < sizeof(matches) / sizeof(matches[0]); ++i) {
    int64_t result = matches[i]();
    if (result) {
      fprintf(stderr, "result match control %u failed: %lld\n", i,
              (long long)result);
      abort();
    }
  }
  result_match_each_observations = 0;
  if (ResultMatchEachNative() != 6 || result_match_each_observations != 6)
    abort();
  interface_controls();
  tuple_interface_controls();
  managed_map_controls();
  tuple_read_mark = TupleObjectMark;
  tuple_observations = 0;
  int64_t tuple_result = GlobalTuples();
  if (tuple_observations != 1)
    abort();
  if (!tuple_result) {
    tuple_read_mark = ReferenceTupleObjectMark;
    tuple_observations = 0;
    tuple_result = ReferenceGlobalTuples();
    if (tuple_observations != 1)
      abort();
  }
  if (!tuple_result)
    tuple_result = CallableTuples();
  if (!tuple_result)
    tuple_result = ReferenceCallableTuples();
  if (!tuple_result)
    tuple_result = TupleWidths();
  if (!tuple_result)
    tuple_result = ReferenceTupleWidths();
  if (tuple_result) {
    fprintf(stderr, "tuple control failed: %lld\n", (long long)tuple_result);
    abort();
  }
  metadata_controls();
  if (BuildValuesCheck())
    abort();
  exit_controls();
  FILE *out = tmpfile(), *err = tmpfile();
  int saved_out = dup(1), saved_err = dup(2);
  if (!out || !err || saved_out < 0 || saved_err < 0 || fflush(NULL) != 0 ||
      dup2(fileno(out), 1) < 0 || dup2(fileno(err), 2) < 0)
    abort();
  int64_t result = Run();
  if (fflush(NULL) != 0 || dup2(saved_out, 1) < 0 || dup2(saved_err, 2) < 0)
    abort();
  close(saved_out);
  close(saved_err);
  const unsigned char expected_out[] =
      "literal %\nwidth=128 256\ni=-3 u=65535 f=1.25 b=true s=\xc2\xb5 e=bad\n"
      "[1, 2]\n[[1, 2], [3]]\n{\"a\": 1, \"b\": 2}\nowned value:7\nplain "
      "colour\nnul:\0:end\n\n";
  const unsigned char expected_err[] = "stderr 17\n";
  check(out, expected_out, sizeof expected_out - 1);
  check(err, expected_err, sizeof expected_err - 1);
  if (fclose(out) != 0 || fclose(err) != 0 || result)
    abort();
  return 0;
}

#include <signal.h>
struct interface_pair {
  uintptr_t data;
  const uintptr_t *table;
};
struct interface_holder {
  int32_t references;
  struct interface_pair view;
  int64_t marker;
};
_Static_assert(sizeof(struct interface_pair) == 16 &&
                   offsetof(struct interface_holder, view) == 8 &&
                   offsetof(struct interface_holder, marker) == 24 &&
                   sizeof(struct interface_holder) == 32,
               "interface layout");
extern void InterfaceRetain(uintptr_t) __asm__("mehfn.retain");
extern void InterfaceRelease(uintptr_t, uintptr_t) __asm__("mehfn.release");
extern void InterfaceStringRelease(uintptr_t) __asm__("mehfn.strRelease");
#define INTERFACE_API(prefix, symbol)                                          \
  extern struct interface_pair prefix##Fresh(int64_t) __asm__(                 \
      symbol ".InterfaceFresh");                                               \
  extern struct interface_pair prefix##Echo(struct interface_pair) __asm__(    \
      symbol ".InterfaceEcho");                                                \
  extern void prefix##Drop(struct interface_pair) __asm__(symbol               \
                                                          ".InterfaceDrop");   \
  extern int64_t prefix##Read(struct interface_pair,                           \
                              int64_t) __asm__(symbol ".InterfaceRead");       \
  extern const struct metadata_text *prefix##Text(                             \
      struct interface_pair) __asm__(symbol ".InterfaceText");                 \
  extern int64_t prefix##Stack(int64_t, int64_t, int64_t, int64_t, int64_t,    \
                               struct interface_pair,                          \
                               int64_t) __asm__(symbol ".InterfaceStack");     \
  extern int64_t prefix##StackControl(struct interface_pair) __asm__(          \
      symbol ".InterfaceStackControl");                                        \
  extern struct interface_holder *prefix##HolderFresh(void) __asm__(           \
      symbol ".InterfaceHolderFresh");                                         \
  extern void prefix##HolderSet(                                               \
      struct interface_holder *,                                               \
      struct interface_pair) __asm__(symbol ".InterfaceHolderSet");            \
  extern void prefix##HolderClear(struct interface_holder *) __asm__(          \
      symbol ".InterfaceHolderClear");                                         \
  extern void prefix##HolderDrop(struct interface_holder *) __asm__(           \
      symbol ".InterfaceHolderDrop");                                          \
  extern int64_t prefix##Locals(void) __asm__(symbol ".InterfaceLocals");      \
  extern int64_t prefix##GlobalRead(void) __asm__(symbol                       \
                                                  ".InterfaceGlobalRead");     \
  extern void prefix##Globals(void) __asm__(symbol ".InterfaceGlobals");       \
  extern int64_t prefix##Closure(void) __asm__(symbol ".InterfaceClosure")
INTERFACE_API(NativeInterface, "formatprobe");
INTERFACE_API(ReferenceInterface, "mehfn");
#undef INTERFACE_API
extern void NativeInterfaceNil(void) __asm__("formatprobe.InterfaceNil");
extern void ReferenceInterfaceNil(void) __asm__("mehfn.InterfaceNil");
static unsigned interface_deaths, interface_observations;
static int64_t interface_sum;
static int64_t (*interface_observe_read)(void);
void InterfaceDeath(int64_t value) {
  ++interface_deaths;
  interface_sum += value;
}
void InterfaceObserve(void) {
  if (!interface_observe_read || interface_observe_read() != 1063)
    abort();
  ++interface_observations;
}
static void interface_text(const struct metadata_text *text,
                           const char *expected) {
  size_t length = strlen(expected);
  if (!text || text->length != length || memcmp(text->data, expected, length))
    abort();
}
static void interface_descriptor(struct interface_pair view) {
  static const char *keys[] = {
      "4:read1:8:3:64:N0:1:8:3:64:N0:", "4:text0:1:7:6:0:N0:", "6:deinit0:0:"};
  const uintptr_t *descriptor = (const uintptr_t *)view.table[3];
  if (!descriptor || descriptor[0] != 3)
    abort();
  for (unsigned i = 0; i < 3; ++i)
    interface_text((const void *)descriptor[i + 1], keys[i]);
}
struct c_interface_data {
  int32_t references;
  int64_t value;
};
static unsigned c_interface_deaths;
static struct interface_holder *c_interface_clearing;
static void c_interface_drop(uintptr_t value) {
  if (c_interface_clearing &&
      (c_interface_clearing->view.data || c_interface_clearing->view.table))
    abort();
  ++c_interface_deaths;
  free((void *)value);
}
static int64_t c_interface_read(uintptr_t value, int64_t delta) {
  int64_t answer = ((struct c_interface_data *)value)->value + delta;
  InterfaceRelease(value, (uintptr_t)c_interface_drop);
  return answer;
}
static const struct metadata_text c_interface_text = {
    INT32_MAX, (const unsigned char *)"from C", 0, 6};
static const struct metadata_text *c_interface_string(uintptr_t value) {
  InterfaceRelease(value, (uintptr_t)c_interface_drop);
  return &c_interface_text;
}
static const struct metadata_text c_interface_read_key = {
    INT32_MAX, (const unsigned char *)"4:read1:8:3:64:N0:1:8:3:64:N0:", 0,
    sizeof("4:read1:8:3:64:N0:1:8:3:64:N0:") - 1};
static const struct metadata_text c_interface_text_key = {
    INT32_MAX, (const unsigned char *)"4:text0:1:7:6:0:N0:", 0,
    sizeof("4:text0:1:7:6:0:N0:") - 1};
static const uintptr_t c_interface_descriptor[] = {
    2, (uintptr_t)&c_interface_read_key, (uintptr_t)&c_interface_text_key};
static const uintptr_t c_interface_table[] = {
    (uintptr_t)c_interface_drop, (uintptr_t)c_interface_read,
    (uintptr_t)c_interface_string, (uintptr_t)c_interface_descriptor};
struct interface_api {
  struct interface_pair (*fresh)(int64_t);
  struct interface_pair (*echo)(struct interface_pair);
  void (*drop)(struct interface_pair);
  int64_t (*read)(struct interface_pair, int64_t);
  const struct metadata_text *(*text)(struct interface_pair);
  int64_t (*stack)(int64_t, int64_t, int64_t, int64_t, int64_t,
                   struct interface_pair, int64_t);
  int64_t (*stack_control)(struct interface_pair);
  struct interface_holder *(*holder_fresh)(void);
  void (*holder_set)(struct interface_holder *, struct interface_pair);
  void (*holder_clear)(struct interface_holder *);
  void (*holder_drop)(struct interface_holder *);
  int64_t (*locals)(void);
  int64_t (*global_read)(void);
  void (*globals)(void);
  int64_t (*closure)(void);
};
#define INTERFACE_API_VALUE(prefix)                                            \
  {prefix##Fresh,        prefix##Echo,        prefix##Drop,                    \
   prefix##Read,         prefix##Text,        prefix##Stack,                   \
   prefix##StackControl, prefix##HolderFresh, prefix##HolderSet,               \
   prefix##HolderClear,  prefix##HolderDrop,  prefix##Locals,                  \
   prefix##GlobalRead,   prefix##Globals,     prefix##Closure}
/* A nil receiver must trap before evaluating any explicit method argument. */
int64_t InterfaceArgument(void) { _exit(223); }
static void interface_nil(void (*action)(void)) {
  int pipefd[2];
  if (pipe(pipefd) || fflush(NULL))
    abort();
  pid_t child = fork();
  if (child < 0)
    abort();
  if (!child) {
    close(pipefd[0]);
    if (dup2(pipefd[1], 2) < 0)
      _exit(221);
    close(pipefd[1]);
    action();
    _exit(222);
  }
  close(pipefd[1]);
  char output[4096];
  size_t count = 0;
  for (;;) {
    char chunk[512];
    ssize_t size = read(pipefd[0], chunk, sizeof chunk);
    if (size < 0 && errno == EINTR)
      continue;
    if (size < 0)
      abort();
    if (!size)
      break;
    size_t keep = (size_t)size;
    if (keep > sizeof output - 1 - count)
      keep = sizeof output - 1 - count;
    memcpy(output + count, chunk, keep);
    count += keep;
  }
  output[count] = 0;
  close(pipefd[0]);
  int status;
  if (waitpid(child, &status, 0) != child || !WIFSIGNALED(status) ||
      WTERMSIG(status) != SIGABRT ||
      !strstr(output, "runtime: nil dereference"))
    abort();
}
static void interface_controls(void) {
  interface_nil(NativeInterfaceNil);
  interface_nil(ReferenceInterfaceNil);
  const struct interface_api apis[] = {INTERFACE_API_VALUE(NativeInterface),
                                       INTERFACE_API_VALUE(ReferenceInterface)};
  for (unsigned i = 0; i < 2; ++i) {
    const struct interface_api *api = &apis[i];
    unsigned deaths = interface_deaths;
    int64_t sum = interface_sum;
    struct interface_pair value = api->fresh(10);
    if (!value.data || !value.table || *(int32_t *)value.data != 1)
      abort();
    interface_descriptor(value);
    if (api->read(value, 3) != 13 || api->stack_control(value) != 31 ||
        /* The native public boundary follows SysV aggregate rollback.
           LLVM IR aggregate arguments use its internal split convention. */
        (i == 0 && api->stack(1, 2, 3, 4, 5, value, 6) != 31) ||
        *(int32_t *)value.data != 1)
      abort();
    InterfaceRetain(value.data);
    if (((int64_t (*)(uintptr_t, int64_t))value.table[1])(value.data, 4) !=
            14 ||
        *(int32_t *)value.data != 1)
      abort();
    const struct metadata_text *text = api->text(value);
    interface_text(text, "view:10");
    InterfaceStringRelease((uintptr_t)text);
    struct interface_pair alias = api->echo(value);
    if (alias.data != value.data || alias.table != value.table ||
        *(int32_t *)value.data != 2)
      abort();
    api->drop(value);
    if (*(int32_t *)alias.data != 1)
      abort();
    api->drop(alias);
    if (interface_deaths != deaths + 1 || interface_sum != sum + 10)
      abort();
    if (api->locals() != 0 || interface_deaths != deaths + 4 ||
        interface_sum != sum + 100)
      abort();
    if (api->closure() != 71 || interface_deaths != deaths + 5 ||
        interface_sum != sum + 170)
      abort();
    interface_observe_read = api->global_read;
    interface_observations = 0;
    api->globals();
    if (interface_observations != 1 || interface_deaths != deaths + 7 ||
        interface_sum != sum + 293)
      abort();
    struct c_interface_data *data = calloc(1, sizeof *data);
    if (!data)
      abort();
    data->references = 1;
    data->value = 80;
    value = (struct interface_pair){(uintptr_t)data, c_interface_table};
    if (api->read(value, 2) != 82 || data->references != 1)
      abort();
    text = api->text(value);
    interface_text(text, "from C");
    InterfaceStringRelease((uintptr_t)text);
    struct interface_holder *holder = api->holder_fresh();
    if (!holder || holder->references != 1 || holder->view.data ||
        holder->view.table || holder->marker)
      abort();
    api->holder_set(holder, value);
    if (holder->view.data != value.data || holder->view.table != value.table ||
        holder->marker != 7 || data->references != 2)
      abort();
    unsigned c_deaths = c_interface_deaths;
    api->drop(value);
    c_interface_clearing = holder;
    api->holder_clear(holder);
    c_interface_clearing = NULL;
    if (c_interface_deaths != c_deaths + 1 || holder->view.data ||
        holder->view.table)
      abort();
    api->holder_drop(holder);
  }
}
#undef INTERFACE_API_VALUE

extern struct interface_pair
NativeTupleInterfaceFresh(int64_t) __asm__("formatprobe.TupleInterfaceFresh");
extern void NativeTupleInterfaceDrop(struct interface_pair) __asm__(
    "formatprobe.TupleInterfaceDrop");
extern int64_t
NativeTupleInterfaceControl(void) __asm__("formatprobe.TupleInterfaceControl");
extern int64_t
ReferenceTupleInterfaceControl(void) __asm__("mehfn.TupleInterfaceControl");
extern void
NativeTupleInterfaceNil(void) __asm__("formatprobe.TupleInterfaceNil");
extern void ReferenceTupleInterfaceNil(void) __asm__("mehfn.TupleInterfaceNil");
static unsigned tuple_interface_deaths;
static int64_t tuple_interface_sum;
void TupleInterfaceDeath(int64_t value) {
  ++tuple_interface_deaths;
  tuple_interface_sum += value;
}
struct tuple_interface_read_result {
  int64_t count;
  const struct metadata_text *problem;
};
struct tuple_interface_bytes {
  int32_t references;
  int64_t length, capacity;
  const unsigned char *data;
  uintptr_t storage, view;
};
static void tuple_interface_controls(void) {
  int64_t (*controls[])(void) = {NativeTupleInterfaceControl,
                                 ReferenceTupleInterfaceControl};
  for (unsigned i = 0; i < 2; ++i) {
    unsigned deaths = tuple_interface_deaths;
    int64_t sum = tuple_interface_sum;
    if (controls[i]() || tuple_interface_deaths != deaths + 3 ||
        tuple_interface_sum != sum + 63)
      abort();
  }
  // Call an actual native method table entry using its private result pointer.
  // The method consumes the receiver hold, as it does through source dispatch.
  struct interface_pair view = NativeTupleInterfaceFresh(41);
  const struct tuple_interface_bytes buffer = {
      INT32_MAX, 3, 3, (const unsigned char *)"abc", 0, 0};
  struct tuple_interface_read_result result = {0};
  typedef void (*read_method)(struct tuple_interface_read_result *, uintptr_t,
                              const struct tuple_interface_bytes *, int64_t);
  InterfaceRetain(view.data);
  ((read_method)view.table[2])(&result, view.data, &buffer, 7);
  if (result.count != 51 || *(int32_t *)view.data != 1)
    abort();
  interface_text(result.problem, "tuple:41");
  InterfaceStringRelease((uintptr_t)result.problem);
  unsigned deaths = tuple_interface_deaths;
  int64_t sum = tuple_interface_sum;
  NativeTupleInterfaceDrop(view);
  if (tuple_interface_deaths != deaths + 1 || tuple_interface_sum != sum + 41)
    abort();
  interface_nil(NativeTupleInterfaceNil);
  interface_nil(ReferenceTupleInterfaceNil);
}

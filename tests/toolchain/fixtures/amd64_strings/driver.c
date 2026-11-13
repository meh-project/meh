#include <inttypes.h>
#include <setjmp.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>
struct text {
  int32_t refs;
  const unsigned char *data;
  uint64_t capacity, length;
};
#define CLOBBER()                                                              \
  __asm__ volatile(                                                            \
      "mov $17,%%rax; mov $19,%%rdi; mov $23,%%rsi; mov $29,%%r10; mov "       \
      "$31,%%r11; pxor %%xmm0,%%xmm0; pxor %%xmm1,%%xmm1" ::                   \
          : "rax", "rdi", "rsi", "r10", "r11", "xmm0", "xmm1", "memory");
static void *blocks[4096];
static size_t sizes[4096];
static bool live[4096];
static unsigned value_kind[4096];
static unsigned count, freed, concats, appends, prepends;
static bool in_list_callback;
static uintptr_t expected_list_value;
static unsigned expected_list_kind;
static unsigned list_callback_count;
static unsigned list_deaths;
static int64_t list_death_sum;
void ListBoxDeath(int64_t value) {
  ++list_deaths;
  list_death_sum += value;
}
static int64_t loop_deaths;
int64_t LoopDeaths(void) { return loop_deaths; }
void LoopDeath(int64_t value) {
  if (value != loop_deaths % 2 + 1)
    abort();
  ++loop_deaths;
}
static unsigned death_phase;
static uintptr_t dying_outer, dying_text, dying_child, dying_record,
    dying_record_text;
static unsigned method_cleanup_phase;
static bool method_take;
void MethodTakeMode(bool value) {
  if (method_cleanup_phase)
    abort();
  method_take = value;
}
static uintptr_t method_other, method_text, method_record, method_source;
void MethodSource(uint64_t address) { method_source = address; }
bool MethodReference(uint64_t address, int64_t expected) {
  return *(int32_t *)(uintptr_t)address == expected;
}
void MethodObserve(uint64_t other, uint64_t text, uint64_t record) {
  if (method_cleanup_phase || record == method_source ||
      *(int32_t *)(uintptr_t)other != 1)
    abort();
  method_other = other;
  method_text = text;
  method_record = record;
  method_cleanup_phase = 1;
}
void MethodAfter(void) {
  if (method_cleanup_phase != 4)
    abort();
  method_cleanup_phase = 0;
}
static bool constructor_tracking;
static unsigned constructor_events;
static uintptr_t constructor_owner;
void ConstructorEvent(uint64_t mark) {
  if (mark != ++constructor_events)
    abort();
  if (mark == 2) {
    const uint64_t *owner = (const void *)constructor_owner;
    const struct text *text = (const void *)(uintptr_t)owner[1];
    const uintptr_t *cell = (const void *)(uintptr_t)owner[3];
    if (*(const int32_t *)owner != 2 || !text || text->length || owner[2] ||
        !cell || ((const struct text *)cell[0])->length || cell[1] ||
        owner[4] || owner[5])
      abort();
  }
}
static uintptr_t string_base(const unsigned char *data) {
  uintptr_t result;
  memcpy(&result, data - 8, sizeof result);
  return result;
}
static void store_base(const unsigned char *data, uintptr_t base) {
  memcpy((void *)(data - 8), &base, sizeof base);
}
static unsigned field_events;
void FieldEvent(uint64_t mark) {
  if (mark != ++field_events)
    abort();
}
extern uint64_t FieldUpdates(void) __asm__("strings.FieldUpdates");
static void fail(const char *s) {
  fprintf(stderr, "strings: %s\n", s);
  abort();
}
static unsigned index_of(uintptr_t p) {
  for (unsigned i = count; i > 0; i--)
    if ((uintptr_t)blocks[i - 1] == p && live[i - 1])
      return i - 1;
  fail("dead/untracked allocation");
  return 0;
}
static void callback_argument(uintptr_t p, unsigned kind) {
  if (in_list_callback && expected_list_kind == kind) {
    if (p != expected_list_value)
      fail("list callback word ABI");
    in_list_callback = false;
  }
}
static void death_step(unsigned expected) {
  if (death_phase != expected)
    fail("destructor cleanup order");
  ++death_phase;
}
void OuterDeath(uint64_t address, uint64_t text, uint64_t child,
                uint64_t record) {
  const struct text *label = (const void *)(uintptr_t)text;
  const uintptr_t *cell = (const void *)(uintptr_t)record;
  const uint64_t *inner = (const void *)(uintptr_t)child;
  (void)index_of(address);
  (void)index_of(child);
  (void)index_of(record);
  if (*(int32_t *)(uintptr_t)address != INT32_MAX || *(int32_t *)inner != 1 ||
      inner[1] != 17 || label->length != 6 ||
      memcmp(label->data, "deinit", 6) || cell[1] != 41 ||
      ((const struct text *)cell[0])->length != 6 ||
      memcmp(((const struct text *)cell[0])->data, "record", 6))
    fail("destructor observed dead fields or wrong header");
  dying_outer = address;
  dying_text = text;
  dying_child = child;
  dying_record = record;
  dying_record_text = cell[0];
  death_step(0);
}
void ChildDeath(uint64_t address) {
  if (address != dying_child || *(int32_t *)(uintptr_t)address != INT32_MAX)
    fail("nested destructor header");
  death_step(2);
}
bool CheckDeath(uint64_t expected) {
  bool matches = death_phase == expected;
  if (matches && expected == 9) {
    death_phase = 0;
    dying_outer = dying_text = dying_child = dying_record = dying_record_text =
        0;
  }
  return matches;
}
uintptr_t raw_alloc(uint64_t size) __asm__("mehfn.runtimeRawAlloc");
uintptr_t raw_alloc(uint64_t size) {
  if (count == 4096)
    fail("capacity");
  void *p = malloc(size ? (size_t)size : 1);
  if (!p)
    abort();
  memset(p, 0xa5, (size_t)size);
  blocks[count] = p;
  sizes[count] = (size_t)size;
  value_kind[count] = 0;
  live[count++] = true;
  return (uintptr_t)p;
}
void raw_free(uintptr_t p) __asm__("mehfn.runtimeRawFree");
void raw_free(uintptr_t p) {
  if (!p)
    return;
  if (death_phase) {
    if (p == dying_text)
      death_step(1);
    else if (p == dying_child)
      death_step(4);
    else if (p == dying_record_text)
      death_step(5);
    else if (p == dying_record)
      death_step(6);
    else if (p == dying_outer)
      death_step(8);
  }
  if (method_cleanup_phase) {
    unsigned expected = p == method_text     ? (method_take ? 2 : 1)
                        : p == method_other  ? (method_take ? 1 : 2)
                        : p == method_record ? 3
                                             : 0;
    if (expected) {
      if (method_cleanup_phase != expected)
        abort();
      ++method_cleanup_phase;
    }
  }
  unsigned i = index_of(p);
  live[i] = false;
  freed++;
  memset((void *)p, 0xdd, sizes[i]); /* Quarantine until the iteration ends, so
                                        stale reads see poison. */
  CLOBBER();
}
uintptr_t class_alloc(uint64_t n) __asm__("mehfn.classAlloc");
uintptr_t class_alloc(uint64_t n) {
  uintptr_t p = raw_alloc(n);
  value_kind[index_of(p)] = 2;
  *(int32_t *)p = 1;
  if (constructor_tracking && n == 48) {
    constructor_tracking = false;
    constructor_owner = p;
    ConstructorEvent(1);
  }
  return p;
}
void retain(uintptr_t p) __asm__("mehfn.retain");
void retain(uintptr_t p) {
  if (p && *(int32_t *)p != INT32_MAX) {
    (void)index_of(p);
    ++*(int32_t *)p;
  }
}
void release(uintptr_t p, void (*drop)(uintptr_t)) __asm__("mehfn.release");
void release(uintptr_t p, void (*drop)(uintptr_t)) {
  callback_argument(p, 2);
  if (p && *(int32_t *)p != INT32_MAX) {
    (void)index_of(p);
    if (--*(int32_t *)p == 0)
      drop(p);
  }
}
void weak_nil(uintptr_t p) __asm__("mehfn.weakNil");
void weak_nil(uintptr_t p) {
  (void)index_of(p);
  if (death_phase && (p == dying_child || p == dying_outer)) {
    if (*(int32_t *)p != INT32_MAX)
      fail("destructor weak invalidation header");
    death_step(p == dying_child ? 3 : 7);
  }
}
void str_retain(uintptr_t p) __asm__("mehfn.strRetain");
void str_retain(uintptr_t p) {
  retain(p);
  CLOBBER();
}
void str_release(uintptr_t p) __asm__("mehfn.strRelease");
void str_release(uintptr_t p) {
  callback_argument(p, 1);
  if (!p || *(int32_t *)p == INT32_MAX)
    return;
  (void)index_of(p);
  struct text *s = (void *)p;
  if (--s->refs == 0) {
    uintptr_t data = s->capacity ? string_base(s->data) : (uintptr_t)s->data;
    raw_free(data);
    raw_free(p);
  }
  CLOBBER();
}
static uintptr_t make(const unsigned char *a, size_t alen,
                      const unsigned char *b, size_t blen) {
  size_t len = alen + blen;
  uintptr_t base = raw_alloc(24 + len + 1);
  struct text *s = (void *)raw_alloc(sizeof *s);
  value_kind[index_of((uintptr_t)s)] = 1;
  s->refs = 1;
  s->data = (void *)(base + 24);
  s->capacity = len + 1;
  s->length = len;
  store_base(s->data, base);
  if (alen)
    memcpy((void *)s->data, a, alen);
  if (blen)
    memcpy((void *)(s->data + alen), b, blen);
  ((unsigned char *)s->data)[len] = 0;
  return (uintptr_t)s;
}
uintptr_t concat(uintptr_t a, uintptr_t b) __asm__("mehfn.strConcat");
uintptr_t signed_text(int64_t value) __asm__("mehfn.fmtIntString");
uintptr_t signed_text(int64_t value) {
  char bytes[32];
  int n = snprintf(bytes, sizeof bytes, "%" PRId64, value);
  return make((const unsigned char *)bytes, (size_t)n, NULL, 0);
}
uintptr_t unsigned_text(uint64_t value) __asm__("mehfn.fmtUintString");
uintptr_t unsigned_text(uint64_t value) {
  char bytes[32];
  int n = snprintf(bytes, sizeof bytes, "%" PRIu64, value);
  return make((const unsigned char *)bytes, (size_t)n, NULL, 0);
}
static uint64_t expected_float;
uintptr_t float_text(double value) __asm__("mehfn.fmtFloatString");
uintptr_t float_text(double value) {
  uint64_t bits;
  memcpy(&bits, &value, sizeof bits);
  if (bits != expected_float)
    fail("formatter floating argument bits");
  return make((const unsigned char *)"float", 5, NULL, 0);
}
uintptr_t concat(uintptr_t a, uintptr_t b) {
  ++concats;
  struct text *x = (void *)a, *y = (void *)b;
  if (x->refs != INT32_MAX)
    (void)index_of(a);
  if (y->refs != INT32_MAX)
    (void)index_of(b);
  return make(x->data, (size_t)x->length, y->data, (size_t)y->length);
}
uintptr_t append_string(uintptr_t a, uintptr_t b) __asm__("mehfn.strAppend");
uintptr_t append_string(uintptr_t a, uintptr_t b) {
  ++appends;
  struct text *x = (void *)a, *y = (void *)b;
  uint64_t alen = x->length, blen = y->length;
  if (x->refs == 1 && x->capacity) {
    uint64_t cap = x->capacity;
    while (cap < alen + blen + 1)
      cap = cap < 16 ? 16 : cap * 2;
    if (cap != x->capacity) {
      uintptr_t base = raw_alloc(24 + cap), oldbase = string_base(x->data);
      unsigned char *data = (void *)(base + 24);
      memcpy(data, x->data, (size_t)alen);
      raw_free(oldbase);
      x->data = data;
      x->capacity = cap;
      store_base(data, base);
    }
    memmove((void *)(x->data + alen), y->data, (size_t)blen);
    ((unsigned char *)x->data)[alen + blen] = 0;
    x->length = alen + blen;
    return a;
  }
  uintptr_t result = make(x->data, (size_t)alen, y->data, (size_t)blen);
  str_release(a);
  return result;
}
uintptr_t prepend_string(uintptr_t a, uintptr_t b) __asm__("mehfn.strPrepend");
uintptr_t prepend_string(uintptr_t a, uintptr_t b) {
  ++prepends;
  struct text *x = (void *)a, *y = (void *)b;
  if (x->refs != INT32_MAX)
    (void)index_of(a);
  if (y->refs != INT32_MAX)
    (void)index_of(b);
  uint64_t alen = x->length, blen = y->length;
  if (x->refs == 1 && x->capacity) {
    uintptr_t base = string_base(x->data);
    if ((uintptr_t)x->data - base - 8 >= blen) {
      unsigned char *data = (unsigned char *)x->data - blen;
      memmove(data, y->data, (size_t)blen);
      data[alen + blen] = 0;
      store_base(data, base);
      x->data = data;
      x->length = alen + blen;
      return a;
    }
  }
  uint64_t len = alen + blen, cap = x->capacity;
  if (cap < 16)
    cap = 16;
  while (cap < len + 1 + 16)
    cap *= 2;
  uint64_t head = len + 1;
  if (head < 16)
    head = 16;
  uintptr_t base = raw_alloc(8 + head + cap);
  struct text *r = (void *)raw_alloc(sizeof *r);
  value_kind[index_of((uintptr_t)r)] = 1;
  r->refs = 1;
  r->data = (void *)(base + 8 + head);
  r->capacity = cap;
  r->length = len;
  store_base(r->data, base);
  memcpy((void *)r->data, y->data, (size_t)blen);
  memcpy((void *)(r->data + blen), x->data, (size_t)alen);
  ((unsigned char *)r->data)[len] = 0;
  str_release(a);
  return (uintptr_t)r;
}
extern struct text *Chain(struct text *, struct text *, struct text *,
                          struct text *) __asm__("strings.Chain");
extern struct text *Prepend(struct text *,
                            struct text *) __asm__("strings.Prepend");
extern struct text *ChainSnapshot(void) __asm__("strings.ChainSnapshot");
extern struct text *PrefixSnapshot(void) __asm__("strings.PrefixSnapshot");
extern uint64_t PrependCase(void) __asm__("strings.PrependCase");
static void builders(void) {
  struct text *input = (void *)make((const unsigned char *)"a", 1, NULL, 0);
  unsigned start = count;
  concats = appends = prepends = 0;
  struct text *result = Chain(input, input, input, input);
  if (result != (void *)blocks[start + 1] || result->length != 4 ||
      memcmp(result->data, "aaaa", 4) || input->refs != 1 ||
      count - start != 3 || concats != 1 || appends != 2 || prepends)
    fail("chained concatenation allocation plan");
  str_release((uintptr_t)result);
  str_release((uintptr_t)input);
  struct text prefix = {INT32_MAX, (const unsigned char *)"pre", 0, 3};
  for (unsigned shared = 0; shared < 2; shared++) {
    input = (void *)make((const unsigned char *)"base", 4, NULL, 0);
    if (shared)
      str_retain((uintptr_t)input);
    start = count;
    concats = appends = prepends = 0;
    result = Prepend(input, &prefix);
    if (result->length != 7 || memcmp(result->data, "prebase", 7) ||
        (shared ? result == input || input->length != 4 || input->refs != 1 ||
                      count - start != 2
                : result != input || count != start) ||
        prepends != 1 || concats || appends)
      fail("prepend allocation plan");
    if (shared)
      str_release((uintptr_t)input);
    str_release((uintptr_t)result);
  }
  concats = appends = prepends = 0;
  result = ChainSnapshot();
  if (concats != 3 || appends || prepends || result->length != 13 ||
      memcmp(result->data, "oldvaluetail!", 13))
    fail("chain source snapshot");
  str_release((uintptr_t)result);
  concats = appends = prepends = 0;
  result = PrefixSnapshot();
  if (concats != 1 || appends || prepends != 2 || result->length != 15 ||
      memcmp(result->data, "oldvaluetailend", 15))
    fail("prefix source snapshot");
  str_release((uintptr_t)result);
  field_events = 0;
  if (FieldUpdates() || field_events != 4)
    fail("field order/ownership");
  if (PrependCase())
    fail("prepend identity/alias/headroom");
}
uintptr_t slice_string(uintptr_t address, int64_t lo,
                       int64_t hi) __asm__("mehfn.strSlice");
uintptr_t slice_string(uintptr_t address, int64_t lo, int64_t hi) {
  if (!address)
    return make(NULL, 0, NULL, 0);
  struct text *s = (void *)address;
  if (s->refs != INT32_MAX)
    (void)index_of(address);
  int64_t n = (int64_t)s->length,
          start = lo < 0   ? 0
                  : lo > n ? n
                           : lo,
          end = hi < 0   ? n
                : hi > n ? n
                         : hi;
  return make(s->data + start, end > start ? (size_t)(end - start) : 0, NULL,
              0);
}
extern struct text *Range(struct text *, int64_t,
                          int64_t) __asm__("strings.Range");
extern struct text *From(struct text *, int64_t) __asm__("strings.From");
extern struct text *Until(struct text *, int64_t) __asm__("strings.Until");
extern struct text *All(struct text *) __asm__("strings.All");
extern struct text *SliceTemporary(void) __asm__("strings.SliceTemporary");
extern struct text *SliceSnapshot(void) __asm__("strings.SliceSnapshot");
extern uint64_t Mutation(void) __asm__("strings.Mutation");
static void slices(void) {
  static const unsigned char bytes[] = {'a', 0, 0xc3, 0xb8, 'z'};
  struct text *input = (void *)make(bytes, sizeof bytes, NULL, 0);
  const struct {
    int64_t lo, hi;
    size_t start, len;
  } cases[] = {{0, 5, 0, 5},   {1, 4, 1, 3},
               {-1, -1, 0, 5}, {INT64_MIN, INT64_MAX, 0, 5},
               {3, 2, 3, 0},   {INT64_MAX, INT64_MIN, 5, 0},
               {-2, 2, 0, 2},  {2, INT64_MAX, 2, 3},
               {5, 5, 5, 0}};
  for (size_t j = 0; j < sizeof cases / sizeof cases[0]; j++) {
    struct text *r = Range(input, cases[j].lo, cases[j].hi);
    if (r == input || r->refs != 1 || r->length != cases[j].len ||
        memcmp(r->data, bytes + cases[j].start, cases[j].len))
      fail("slice content/ownership");
    str_release((uintptr_t)r);
  }
  struct text *a = From(input, 2), *b = Until(input, 2), *c = All(input),
              *d = Range(NULL, 0, 5);
  if (a->length != 3 || memcmp(a->data, bytes + 2, 3) || b->length != 2 ||
      memcmp(b->data, bytes, 2) || c->length != 5 ||
      memcmp(c->data, bytes, 5) || d->length != 0 || input->refs != 1)
    fail("omitted/nil slice");
  str_release((uintptr_t)a);
  str_release((uintptr_t)b);
  str_release((uintptr_t)c);
  str_release((uintptr_t)d);
  str_release((uintptr_t)input);
  a = SliceTemporary();
  b = SliceSnapshot();
  if (a->length != 4 || memcmp(a->data, "empo", 4) || b->length != 3 ||
      memcmp(b->data, "bcd", 3))
    fail("temporary/mutating slice");
  str_release((uintptr_t)a);
  str_release((uintptr_t)b);
}
int32_t cmp(uintptr_t a, uintptr_t b) __asm__("mehfn.strCmp");
int32_t cmp(uintptr_t a, uintptr_t b) {
  const struct text *x = (void *)a, *y = (void *)b;
  if (!a || !b)
    return a == b ? 0 : a ? 1 : -1;
  size_t n = (size_t)(x->length < y->length ? x->length : y->length);
  int r = memcmp(x->data, y->data, n);
  return r                        ? (r < 0 ? -1 : 1)
         : x->length == y->length ? 0
         : x->length < y->length  ? -1
                                  : 1;
}
uint64_t byte_at(uintptr_t a, int64_t i) __asm__("mehfn.strByte");
uint64_t byte_at(uintptr_t a, int64_t i) {
  struct text *s = (void *)a;
  if (!a || i < 0 || (uint64_t)i >= s->length)
    fail("bounds");
  return s->data[i];
}
void nil_deref(uintptr_t file, int64_t line) __asm__("mehfn.nilDeref");
static jmp_buf nil_method;
static bool expecting_nil_method;
static unsigned method_arguments;
int64_t MethodArgument(void) {
  ++method_arguments;
  return 1;
}
void nil_deref(uintptr_t file, int64_t line) {
  (void)file;
  (void)line;
  if (expecting_nil_method)
    longjmp(nil_method, 1);
  fail("nil");
}
uintptr_t from_c(uintptr_t data) __asm__("mehfn.strFromCstring");
uintptr_t from_c(uintptr_t data) {
  const unsigned char *s = (void *)data;
  if (!s)
    fail("null C string must use the immortal empty string");
  return make(s, strlen((const char *)s), NULL, 0);
}
const char *CView(const char *s) { return s ? s + 3 : NULL; }
const char *CNull(void) { return NULL; }
const char *CError(const char *s) { return s; }
const char *CErrorNull(void) { return NULL; }
struct error_parts {
  const char *a, *b;
};
void CErrorPair(const char *s, struct error_parts *out) {
  out->a = s;
  out->b = NULL;
}
struct parts {
  const char *a;
  uint64_t n;
  const char *b;
};
void CParts(const char *s, struct parts *out) {
  out->a = s;
  out->n = 37;
  out->b = s + 4;
}
extern struct text *Constant(void) __asm__("strings.Constant");
extern struct text *Default(void) __asm__("strings.Default");
extern struct text *Project(void) __asm__("strings.Project");
extern struct text *Snapshot(void) __asm__("strings.Snapshot");
extern struct text *Move(void) __asm__("strings.Move");
struct pair {
  struct text *a, *b;
};
extern struct pair Pair(struct text *) __asm__("strings.Pair");
extern uint64_t Errors(void) __asm__("strings.Errors");
extern struct text *ErrorDefault(void) __asm__("strings.ErrorDefault");
extern struct text *ErrorEcho(struct text *) __asm__("strings.ErrorEcho");
extern struct pair ErrorPair(struct text *) __asm__("strings.ErrorPair");
extern struct text *ErrorText(struct text *) __asm__("strings.ErrorText");
static void check_text(struct text *s, const char *want) {
  size_t n = strlen(want);
  if (!s || s->length != n || memcmp(s->data, want, n)) {
    fprintf(stderr, "wanted '%s', got '%.*s'\n", want, s ? (int)s->length : 0,
            s ? (const char *)s->data : "");
    fail("text mismatch");
  }
}
extern uint64_t Foreign(void) __asm__("strings.Foreign");
extern struct text *Literal(void) __asm__("strings.Literal");
extern struct text *Echo(struct text *) __asm__("strings.Echo");
extern struct text *Borrow(struct text *) __asm__("strings.Borrow");
extern struct text *Join(struct text *, struct text *) __asm__("strings.Join");
extern int64_t Length(struct text *) __asm__("strings.Length");
extern uint8_t Byte(struct text *, int64_t) __asm__("strings.Byte");
extern uint64_t Run(void) __asm__("strings.Run");
extern uint64_t Methods(void) __asm__("strings.Methods");
extern uint64_t Constructors(void) __asm__("strings.Constructors");
extern uint64_t Destructors(void) __asm__("strings.Destructors");
extern uint64_t
FallibleConstructors(void) __asm__("strings.FallibleConstructors");
extern double NilMethod(void) __asm__("strings.NilMethod");
extern uint64_t NilBorrowedMethod(void) __asm__("strings.NilBorrowedMethod");
extern uint64_t BorrowedReceivers(void) __asm__("strings.BorrowedReceivers");
static void check_nil_method(void) {
  expecting_nil_method = true;
  method_arguments = 0;
  if (setjmp(nil_method) == 0) {
    (void)NilMethod();
    fail("nil method returned");
  }
  expecting_nil_method = false;
  if (method_arguments)
    fail("nil method evaluated arguments");
  expecting_nil_method = true;
  if (setjmp(nil_method) == 0) {
    (void)NilBorrowedMethod();
    fail("nil borrowed method returned");
  }
  expecting_nil_method = false;
  if (method_arguments)
    fail("nil borrowed method evaluated arguments");
}
extern struct text *SignedText(int64_t) __asm__("strings.SignedText");
extern struct text *UnsignedText(uint64_t) __asm__("strings.UnsignedText");
extern struct text *NarrowText(int64_t) __asm__("strings.NarrowText");
extern struct text *ByteText(uint64_t) __asm__("strings.ByteText");
extern struct text *FloatText(double) __asm__("strings.FloatText");
extern struct text *RoundedText(double) __asm__("strings.RoundedText");
extern struct text *BoolText(bool) __asm__("strings.BoolText");
extern struct text *IdentityText(struct text *) __asm__("strings.IdentityText");
extern struct text *
ConversionLifetime(int64_t) __asm__("strings.ConversionLifetime");
static void checked_conversion(struct text *s, const char *want) {
  check_text(s, want);
  str_release((uintptr_t)s);
}
static void conversions(void) {
  const int64_t signed_cases[] = {0, -1, INT64_MIN, INT64_MAX};
  const uint64_t unsigned_cases[] = {0, UINT64_C(1) << 63, UINT64_MAX};
  char want[32];
  for (size_t j = 0; j < sizeof signed_cases / sizeof signed_cases[0]; ++j) {
    snprintf(want, sizeof want, "%" PRId64, signed_cases[j]);
    checked_conversion(SignedText(signed_cases[j]), want);
  }
  for (size_t j = 0; j < sizeof unsigned_cases / sizeof unsigned_cases[0];
       ++j) {
    snprintf(want, sizeof want, "%" PRIu64, unsigned_cases[j]);
    checked_conversion(UnsignedText(unsigned_cases[j]), want);
  }
  checked_conversion(NarrowText(-128), "-128");
  checked_conversion(NarrowText(384), "-128");
  checked_conversion(ByteText(255), "255");
  checked_conversion(ByteText(511), "255");
  checked_conversion(BoolText(false), "false");
  checked_conversion(BoolText(true), "true");
  const uint64_t float_cases[] = {0,
                                  UINT64_C(0x8000000000000000),
                                  UINT64_C(0x3ff199999999999a),
                                  UINT64_C(0xbff199999999999a),
                                  UINT64_C(0x0000000000000001),
                                  UINT64_C(0x7fefffffffffffff),
                                  UINT64_C(0x7ff0000000000000),
                                  UINT64_C(0xfff0000000000000),
                                  UINT64_C(0x7ff8000000001234)};
  for (size_t j = 0; j < sizeof float_cases / sizeof float_cases[0]; ++j) {
    double value;
    memcpy(&value, &float_cases[j], sizeof value);
    expected_float = float_cases[j];
    checked_conversion(FloatText(value), "float");
    double rounded = (double)(float)value;
    memcpy(&expected_float, &rounded, sizeof rounded);
    checked_conversion(RoundedText(value), "float");
  }
  struct text *input = (void *)make((const unsigned char *)"owned", 5, NULL, 0);
  retain((
      uintptr_t)input); /* Transfer a separate owner to the source parameter. */
  struct text *output = IdentityText(input);
  if (input != output || input->refs != 2)
    fail("identity conversion ownership");
  str_release((uintptr_t)input);
  checked_conversion(output, "owned");
  checked_conversion(ConversionLifetime(-17), "-17falsetrue");
}
extern uint64_t ScalarLists(void) __asm__("strings.ScalarLists");
extern struct scalar_list *
ScalarListDefault(void) __asm__("strings.ScalarListDefault");
extern struct scalar_list *
ScalarListEcho(struct scalar_list *) __asm__("strings.ScalarListEcho");
extern int64_t ScalarListAt(struct scalar_list *,
                            int64_t) __asm__("strings.ScalarListAt");
extern double ScalarListFloatAt(struct scalar_list *,
                                int64_t) __asm__("strings.ScalarListFloatAt");
struct scalar_pair {
  struct scalar_list *a;
  uint64_t n;
};
extern struct scalar_pair
ScalarListPair(struct scalar_list *) __asm__("strings.ScalarListPair");
static void scalar_list_controls(void);
extern uint64_t ByteLists(void) __asm__("strings.ByteLists");
struct byte_list;
extern struct byte_list *ByteNew(void) __asm__("strings.ByteNew");
extern struct byte_list *ByteLiteral(void) __asm__("strings.ByteLiteral");
extern struct byte_list *
ByteEcho(struct byte_list *) __asm__("strings.ByteEcho");
extern uint8_t ByteAt(struct byte_list *, int64_t) __asm__("strings.ByteAt");
extern void ByteSet(struct byte_list *, int64_t,
                    uint8_t) __asm__("strings.ByteSet");
extern void ByteAppend(struct byte_list *,
                       uint8_t) __asm__("strings.ByteAppend");
struct byte_pair {
  struct byte_list *a, *b;
};
extern struct byte_pair
BytePair(struct byte_list *) __asm__("strings.BytePair");
static void byte_list_controls(void);
static void byte_string_controls(void);
extern uint64_t ManagedLists(void) __asm__("strings.ManagedLists");
extern uint64_t StringLists(void) __asm__("strings.StringLists");
extern struct text *StringListAt(struct scalar_list *,
                                 int64_t) __asm__("strings.StringListAt");
extern struct text *ErrorListAt(struct scalar_list *,
                                int64_t) __asm__("strings.ErrorListAt");
extern struct scalar_list *
StringListEcho(struct scalar_list *) __asm__("strings.StringListEcho");
extern struct pair
StringListPair(struct scalar_list *) __asm__("strings.StringListPair");
static void string_list_controls(void);
extern int32_t RuneValue(int64_t) __asm__("strings.RuneValue");
extern uint64_t ConstantUnsigned(int64_t) __asm__("strings.ConstantUnsigned");
extern int64_t ConstantSigned(void) __asm__("strings.ConstantSigned");
extern double ConstantFloat(int64_t) __asm__("strings.ConstantFloat");
static void scalar_constant_controls(void) {
  const int32_t runes[] = {65, 233, 128578, 10, 92, 27, 233};
  for (unsigned i = 0; i < sizeof runes / sizeof runes[0]; ++i) {
    int32_t actual = RuneValue((int64_t)i);
    if (actual != runes[i]) {
      fprintf(stderr, "RuneValue(%u)=%" PRId32 ", expected %" PRId32 "\n", i,
              actual, runes[i]);
      fail("rune C result");
    }
  }
  const uint64_t unsigned_values[] = {UINT64_C(0x7fffffffffffffff),
                                      1,
                                      1,
                                      1,
                                      UINT64_C(0x7fffffffffffffff),
                                      UINT64_C(0x7fffffffffffffff),
                                      UINT64_C(0x7fffffffffffffff)};
  for (unsigned i = 0; i < sizeof unsigned_values / sizeof unsigned_values[0];
       ++i) {
    uint64_t actual = ConstantUnsigned((int64_t)i);
    if (actual != unsigned_values[i]) {
      fprintf(stderr,
              "ConstantUnsigned(%u)=%" PRIu64 ", expected %" PRIu64 "\n", i,
              actual, unsigned_values[i]);
      fail("scalar constant unsigned operations");
    }
  }
  if (ConstantSigned() != -1)
    fail("scalar constant signed width");
  const uint64_t floats[] = {UINT64_C(0x3fb999999999999a),
                             UINT64_C(0x3fb99999a0000000),
                             UINT64_C(0x8000000000000000), 1, 0};
  for (unsigned i = 0; i < sizeof floats / sizeof floats[0]; ++i) {
    double value = ConstantFloat((int64_t)i);
    uint64_t bits;
    memcpy(&bits, &value, sizeof bits);
    if (bits != floats[i])
      fail("scalar constant float bits");
  }
}
int main(void) {
  for (unsigned i = 0; i < 32; i++) {
    struct text *literal = Literal();
    if (literal->refs != INT32_MAX || literal->length != 5 ||
        memcmp(literal->data, "hello", 5))
      fail("literal");
    struct text *s = Join(literal, literal);
    if (s->refs != 1 || s->length != 10 || Echo(s) != s || Borrow(s) != s ||
        s->refs != 1 || Length(s) != 10 || Byte(s, 4) != 'o' ||
        Length(NULL) != 0)
      fail("public ABI");
    str_release((uintptr_t)s);
    check_text(Constant(), "constant");
    check_text(Default(), "");
    struct text *project = Project(), *snapshot = Snapshot(), *moved = Move();
    check_text(project, "temporary");
    check_text(snapshot, "oldvaluetail");
    check_text(moved, "move");
    struct pair pair = Pair(project);
    check_text(pair.a, "temporary");
    check_text(pair.b, "temporary!");
    str_release((uintptr_t)pair.a);
    str_release((uintptr_t)pair.b);
    str_release((uintptr_t)project);
    str_release((uintptr_t)snapshot);
    str_release((uintptr_t)moved);
    conversions();
    scalar_list_controls();
    byte_list_controls();
    byte_string_controls();
    scalar_constant_controls();
    string_list_controls();
    if (ErrorDefault() || ErrorEcho(NULL))
      fail("null error ABI");
    struct text *error =
        (void *)make((const unsigned char *)"error", 5, NULL, 0);
    retain((uintptr_t)error);
    if (ErrorEcho(error) != error || error->refs != 2)
      fail("error result ownership");
    str_release((uintptr_t)error);
    struct pair errors = ErrorPair(error);
    if (errors.a != error || errors.b || error->refs != 2)
      fail("error tuple ABI");
    str_release((uintptr_t)errors.a);
    struct text *message = ErrorText(error);
    if (message != error || error->refs != 2)
      fail("error text ownership");
    str_release((uintptr_t)message);
    str_release((uintptr_t)error);
    message = ErrorText(NULL);
    check_text(message, "");
    str_release((uintptr_t)message);
    builders();
    slices();
    check_nil_method();
    constructor_tracking = true;
    constructor_events = 0;
    uint64_t r = Constructors();
    if (constructor_tracking || constructor_events != 5)
      fail("constructor allocation/evaluation order");
    if (!r)
      r = Methods();
    if (!r)
      r = Destructors();
    if (!r)
      r = Errors();
    if (!r)
      r = FallibleConstructors();
    if (!r)
      r = BorrowedReceivers();
    if (!r)
      r = ScalarLists();
    if (!r)
      r = ByteLists();
    if (!r) {
      unsigned before_callbacks = list_callback_count;
      r = StringLists();
      if (!r && list_callback_count == before_callbacks)
        fail("missing list element callbacks");
    }
    if (!r) {
      unsigned before_deaths = list_deaths;
      int64_t before_sum = list_death_sum;
      r = ManagedLists();
      if (!r && (list_deaths != before_deaths + 3 ||
                 list_death_sum != before_sum + 123))
        fail("list class destructor count/value");
    }
    if (!r)
      r = Mutation();
    if (!r)
      r = Run();
    if (!r)
      r = Foreign();
    if (r) {
      fprintf(stderr, "Run=%llu\n", (unsigned long long)r);
      return 1;
    }
    if (count != freed)
      fail("leak");
    for (unsigned j = 0; j < count; j++)
      free(blocks[j]);
    count = freed = 0;
  }
  puts("managed string controls passed");
  return 0;
}

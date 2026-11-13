#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

#define CLOBBER()                                                              \
  __asm__ volatile(                                                            \
      "mov $17,%%rax; mov $19,%%rcx; mov $23,%%rdx; mov $29,%%rsi; mov "       \
      "$31,%%rdi; mov $37,%%r8; mov $41,%%r9; mov $43,%%r10; mov $47,%%r11; "  \
      "pxor %%xmm0,%%xmm0; pxor %%xmm1,%%xmm1; pxor %%xmm2,%%xmm2; pxor "      \
      "%%xmm3,%%xmm3; pxor %%xmm4,%%xmm4; pxor %%xmm5,%%xmm5; pxor "           \
      "%%xmm6,%%xmm6; pxor %%xmm7,%%xmm7; pxor %%xmm8,%%xmm8; pxor "           \
      "%%xmm9,%%xmm9; pxor %%xmm10,%%xmm10; pxor %%xmm11,%%xmm11; pxor "       \
      "%%xmm12,%%xmm12; pxor %%xmm13,%%xmm13; pxor %%xmm14,%%xmm14; pxor "     \
      "%%xmm15,%%xmm15; " ::                                                   \
          : "rax", "rcx", "rdx", "rsi", "rdi", "r8", "r9", "r10", "r11",       \
            "xmm0", "xmm1", "xmm2", "xmm3", "xmm4", "xmm5", "xmm6", "xmm7",    \
            "xmm8", "xmm9", "xmm10", "xmm11", "xmm12", "xmm13", "xmm14",       \
            "xmm15", "memory")
struct object {
  int32_t refs;
  int64_t value;
};
struct table {
  void (*drop)(uint64_t);
  void *invoke;
  const uint64_t *descriptor;
};
struct callable {
  struct object *data;
  const struct table *table;
};
static unsigned deaths, retains, releases, calls;
static bool ordered;
static int64_t total;
static void require(bool ok, const char *what) {
  if (!ok) {
    fprintf(stderr, "typed callback: %s\n", what);
    abort();
  }
}
static void drop(uint64_t address) {
  struct object *p = (void *)(uintptr_t)address;
  require(p->refs == 0, "destruction reference count");
  p->value = -9999;
  ++deaths;
  free(p);
}
void retain(uint64_t address) __asm__("mehfn.retain");
void retain(uint64_t address) {
  if (address) {
    struct object *p = (void *)(uintptr_t)address;
    require(p->refs > 0, "retain live receiver");
    ++p->refs;
    ++retains;
  }
  CLOBBER();
}
void release(uint64_t address, uint64_t destructor) __asm__("mehfn.release");
void release(uint64_t address, uint64_t destructor) {
  if (address) {
    struct object *p = (void *)(uintptr_t)address;
    require(p->refs > 0, "release live receiver");
    ++releases;
    if (--p->refs == 0)
      ((void (*)(uint64_t))(uintptr_t)destructor)(address);
  }
  CLOBBER();
}
static void consume(struct object *p) {
  require(p->refs == (ordered ? 1 : 2), "invoke retained receiver");
  ++calls;
  release((uintptr_t)p, (uintptr_t)drop);
}
static int64_t scalar(struct object *p, int64_t value) {
  int64_t result = p->value + value;
  consume(p);
  CLOBBER();
  return result;
}
// Invoke entries follow Meh's widened integer lanes, including narrow source
// types. Public library entries below retain their declared C widths.
static int64_t narrow(struct object *p, int64_t a, uint64_t b, bool flag) {
  require(a == -3 && b == 254 && flag, "narrow arguments");
  consume(p);
  CLOBBER();
  return -7;
}
static int64_t widened(struct object *p, int64_t value) {
  require(value == 240, "widened narrow intermediate argument");
  consume(p);
  CLOBBER();
  return value;
}
static bool boolean(struct object *p, int64_t value) {
  consume(p);
  CLOBBER();
  return value != 0;
}
static double floating(struct object *p, double value, int64_t seed) {
  double result = value * 2 + (double)seed + (double)p->value;
  consume(p);
  CLOBBER();
  return result;
}
static double float_width(struct object *p, double value) {
  consume(p);
  CLOBBER();
  return value;
}
static void nothing(struct object *p, int64_t value) {
  total += value + p->value;
  consume(p);
  CLOBBER();
}
static double stacked(struct object *p, int64_t a, int64_t b, int64_t c,
                      int64_t d, int64_t e, int64_t f, int64_t g, int64_t h,
                      int64_t i, double j, double k, double l, double m,
                      double n, double o, double q, double r, double s) {
  require(a == 1 && b == 2 && c == 3 && d == 4 && e == 5 && f == 6 && g == 7 &&
              h == 8 && i == 9,
          "GP and stack arguments");
  require(j == 0.25 && k == 1.25 && l == 2.25 && m == 3.25 && n == 4.25 &&
              o == 5.25 && q == 6.25 && r == 7.25 && s == 8.25,
          "SSE and stack arguments");
  double result = (double)p->value + j + k + l + m + n + o + q + r + s;
  consume(p);
  CLOBBER();
  return result;
}
static const uint64_t descriptor = 0;
static struct table scalar_table = {drop, scalar, &descriptor};
static int64_t wrong(struct object *p, int64_t value) {
  (void)p;
  (void)value;
  abort();
}
int64_t DropOwner(uint64_t address) {
  struct object *p = (void *)(uintptr_t)address;
  require(p->refs == 2, "hold precedes argument evaluation");
  scalar_table.invoke = wrong;
  release(address, (uintptr_t)drop);
  return 5;
}
#define DECLARE(name, result, ...)                                             \
  extern result name(__VA_ARGS__) __asm__("callbacks." #name)
DECLARE(Invoke, int64_t, struct callable, int64_t);
DECLARE(Grouped, int64_t, struct callable, int64_t);
DECLARE(Forward, int64_t, struct callable, int64_t);
DECLARE(Twice, int64_t, struct callable, int64_t);
DECLARE(Boundary, int64_t, int64_t, int64_t, int64_t, int64_t, int64_t,
        struct callable, int64_t);
DECLARE(Narrow, int64_t, struct callable, int64_t, uint64_t, bool);
DECLARE(Boolean, bool, struct callable, int64_t);
DECLARE(Widened, int64_t, struct callable, int64_t);
DECLARE(ByteArgument, int64_t, struct callable, int8_t);
DECLARE(UnsignedArgument, int64_t, struct callable, uint8_t);
DECLARE(ByteResult, int8_t, struct callable, int64_t);
DECLARE(UnsignedResult, uint8_t, struct callable, int64_t);
DECLARE(Floating, double, struct callable, double, int64_t);
DECLARE(FloatWidth, double, struct callable);
DECLARE(Nothing, void, struct callable, int64_t);
DECLARE(Ordered, int64_t, struct callable, uint64_t);
DECLARE(Stacked, double, struct callable);
int main(void) {
  struct object *p = malloc(sizeof(*p));
  require(p != NULL, "allocation");
  p->refs = 1;
  p->value = 10;
  struct callable cb = {p, &scalar_table};
  require(Invoke(cb, 32) == 42 && p->refs == 1,
          "direct result and borrowed owner");
  require(Grouped(cb, 31) == 41 && p->refs == 1, "grouped invocation");
  require(Forward(cb, 30) == 40 && p->refs == 1,
          "forwarded callable ownership");
  require(Twice(cb, 2) == 25 && p->refs == 1,
          "volatile live values and repeated calls");
  require(Boundary(1, 2, 3, 4, 5, cb, 6) == 31 && p->refs == 1,
          "aggregate register rollback");
  require(ByteArgument(cb, -3) == 7 && UnsignedArgument(cb, 254) == 264,
          "public C narrow arguments");
  require(ByteResult(cb, 239) == -7 && UnsignedResult(cb, 245) == 255,
          "public C narrow results");
  struct table wt = {drop, widened, &descriptor};
  cb.table = &wt;
  require(Widened(cb, 120) == 240, "widened private argument");
  struct table nt = {drop, narrow, &descriptor};
  cb.table = &nt;
  require(Narrow(cb, -3, 510, true) == -7, "signed result");
  struct table bt = {drop, boolean, &descriptor};
  cb.table = &bt;
  require(Boolean(cb, 7) && !Boolean(cb, 0), "canonical C boolean result");
  struct table ft = {drop, floating, &descriptor};
  cb.table = &ft;
  require(Floating(cb, 2.5, 3) == 45.75, "FP result and live values");
  struct table fw = {drop, float_width, &descriptor};
  cb.table = &fw;
  require(FloatWidth(cb) == 1.0, "widened float32 and explicit rounding");
  struct table vt = {drop, nothing, &descriptor};
  cb.table = &vt;
  Nothing(cb, 2);
  require(total == 25 && p->refs == 1, "void invocation");
  struct table st = {drop, stacked, &descriptor};
  cb.table = &st;
  require(Stacked(cb) == 48.25, "mixed register banks and stack");
  require(p->refs == 1 && deaths == 0, "all borrowed calls balance holds");
  cb.table = &scalar_table;
  ordered = true;
  require(Ordered(cb, (uintptr_t)p) == 15,
          "snapshot invocation survives argument owner replacement");
  require(deaths == 1 && calls == 21 && retains == 21 && releases == 22,
          "exact callback lifetime");
  return 0;
}

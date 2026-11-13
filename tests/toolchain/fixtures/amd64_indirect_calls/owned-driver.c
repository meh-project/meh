#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

static unsigned allocations, frees, retains, releases, allocated_bytes;
static int64_t expected_global = -1;
extern int64_t GlobalRead(void) __asm__("callbacks.GlobalRead");
extern void GlobalSet(int64_t) __asm__("callbacks.GlobalSet");
extern void GlobalClear(void) __asm__("callbacks.GlobalClear");
void ExpectGlobal(int64_t value) { expected_global = value; }

#define CLOBBER()                                                              \
  __asm__ volatile(                                                            \
      "mov $17,%%rax; mov $19,%%rdx; mov $23,%%rdi; mov $29,%%rsi; mov "       \
      "$31,%%r10; mov $37,%%r11; pxor %%xmm0,%%xmm0; pxor %%xmm1,%%xmm1" ::    \
          : "rax", "rdx", "rdi", "rsi", "r10", "r11", "xmm0", "xmm1",          \
            "memory")
static void require(bool ok, const char *what) {
  if (!ok) {
    fprintf(stderr, "owned callable: %s\n", what);
    abort();
  }
}
uintptr_t allocate(uint64_t size) __asm__("mehfn.classAlloc");
uintptr_t allocate(uint64_t size) {
  require(size == 4 || size == 16, "callable and capture allocation size");
  int32_t *p = calloc(1, size);
  require(p != NULL, "allocation");
  *p = 1;
  ++allocations;
  allocated_bytes += (unsigned)size;
  return (uintptr_t)p;
}
void retain(uintptr_t p) __asm__("mehfn.retain");
void retain(uintptr_t p) {
  if (p) {
    require(*(int32_t *)p > 0, "retain live owner");
    ++*(int32_t *)p;
    ++retains;
  }
  CLOBBER();
}
void release(uintptr_t p, void (*drop)(uintptr_t)) __asm__("mehfn.release");
void release(uintptr_t p, void (*drop)(uintptr_t)) {
  if (p) {
    require(*(int32_t *)p > 0, "release live owner");
    ++releases;
    if (--*(int32_t *)p == 0) {
      require(drop != NULL, "deallocator");
      drop(p);
    }
  }
  CLOBBER();
}
void destroy(uintptr_t p) __asm__("mehfn.runtimeRawFree");
void destroy(uintptr_t p) {
  if (expected_global >= 0)
    require(GlobalRead() == expected_global,
            "publish before destructor re-entry");
  require(*(int32_t *)p == 0, "destroy final owner");
  ++frees;
  free((void *)p);
  CLOBBER();
}
void weak_nil(uintptr_t p) __asm__("mehfn.weakNil");
void weak_nil(uintptr_t p) { require(p != 0, "weak cleanup receiver"); }
void nil_deref(uintptr_t file, int64_t line) __asm__("mehfn.nilDeref");
void nil_deref(uintptr_t file, int64_t line) {
  (void)file;
  fprintf(stderr, "unexpected nil capture at line %ld\n", line);
  abort();
}

#define DECLARE(name) extern int64_t name(void) __asm__("callbacks." #name)
DECLARE(Local);
DECLARE(Alias);
DECLARE(Replace);
DECLARE(Move);
DECLARE(Share);
DECLARE(OwnedArgument);
DECLARE(BorrowedTemporary);
DECLARE(BorrowedLocal);
DECLARE(OwnedLocal);
DECLARE(Returned);
DECLARE(Taken);
DECLARE(BorrowedResult);
DECLARE(BorrowedReassign);
DECLARE(Nil);
DECLARE(Loop);
DECLARE(Equality);
DECLARE(Discard);
DECLARE(ClosureLocal);
DECLARE(ClosureMutate);
DECLARE(ClosureReturned);
DECLARE(ClosureShadow);
DECLARE(ClosureNested);
DECLARE(ClosureLoop);
DECLARE(ClosureEmpty);
DECLARE(ClosureFloating);
DECLARE(ClosureOwner);
DECLARE(GlobalLifetime);
DECLARE(GlobalAlias);
DECLARE(GlobalShadow);
DECLARE(GlobalReentry);
extern int64_t Branch(bool) __asm__("callbacks.Branch");
struct test {
  const char *name;
  int64_t (*run)(void);
  unsigned allocations, bytes;
};
struct table {
  void (*drop)(uintptr_t);
  int64_t (*invoke)(uintptr_t, int64_t);
  const uint64_t *descriptor;
};
struct callable {
  uintptr_t data;
  const struct table *table;
};
struct string {
  int32_t refs;
  const unsigned char *data;
  int64_t capacity, length;
};
extern struct callable Maker(void) __asm__("callbacks.Maker");
extern struct callable Empty(void) __asm__("callbacks.Empty");
extern struct callable Pass(struct callable) __asm__("callbacks.Pass");
extern struct callable Stacked(int64_t, int64_t, int64_t, int64_t, int64_t,
                               struct callable,
                               int64_t) __asm__("callbacks.Stacked");
int main(void) {
  require(GlobalRead() == 0, "cold nil global storage");
  const struct test tests[] = {
      {"local", Local, 1, 0},
      {"alias", Alias, 1, 0},
      {"replace", Replace, 2, 0},
      {"move", Move, 1, 0},
      {"share", Share, 1, 0},
      {"owned argument", OwnedArgument, 1, 0},
      {"borrowed temporary", BorrowedTemporary, 1, 0},
      {"borrowed local", BorrowedLocal, 1, 0},
      {"owned local", OwnedLocal, 1, 0},
      {"returned", Returned, 1, 0},
      {"taken", Taken, 1, 0},
      {"borrowed result", BorrowedResult, 1, 0},
      {"borrowed reassignment", BorrowedReassign, 2, 0},
      {"nil", Nil, 0, 0},
      {"loop", Loop, 4, 0},
      {"equality", Equality, 5, 0},
      {"discard", Discard, 2, 0},
      {"closure local", ClosureLocal, 1, 16},
      {"closure mutation", ClosureMutate, 1, 16},
      {"closure result", ClosureReturned, 1, 16},
      {"closure shadow", ClosureShadow, 1, 16},
      {"nested closure", ClosureNested, 2, 32},
      {"closure loop", ClosureLoop, 3, 48},
      {"empty closure", ClosureEmpty, 1, 4},
      {"floating closure", ClosureFloating, 1, 16},
      {"owned capture", ClosureOwner, 2, 32},
      {"global lifetime", GlobalLifetime, 1, 16},
      {"global alias", GlobalAlias, 1, 16},
      {"global shadow", GlobalShadow, 2, 32},
      {"global re-entry", GlobalReentry, 2, 32}};
  for (unsigned i = 0; i < sizeof tests / sizeof tests[0]; ++i) {
    allocations = frees = retains = releases = allocated_bytes = 0;
    expected_global = -1;
    int64_t result = tests[i].run();
    if (result != 42 || allocations != tests[i].allocations ||
        allocated_bytes !=
            (tests[i].bytes ? tests[i].bytes : 4 * tests[i].allocations) ||
        frees != allocations || releases != retains + allocations) {
      fprintf(stderr,
              "%s: result=%ld allocations=%u frees=%u retains=%u releases=%u\n",
              tests[i].name, result, allocations, frees, retains, releases);
      return 1;
    }
  }
  expected_global = -1;
  allocations = frees = retains = releases = allocated_bytes = 0;
  GlobalSet(42);
  require(allocations == 1 && frees == 0 && GlobalRead() == 42,
          "global survives C export return");
  GlobalClear();
  require(frees == 1 && releases == retains + 1 && GlobalRead() == 0,
          "C clears global owner");
  for (unsigned flag = 0; flag < 2; ++flag) {
    allocations = frees = retains = releases = allocated_bytes = 0;
    require(Branch(flag) == 42, "branch result");
    require(allocations == 1 && frees == 1 && releases == retains + 1,
            "branch ownership");
  }
  allocations = frees = retains = releases = allocated_bytes = 0;
  struct callable callback = Maker();
  require(callback.data && callback.table && callback.table->drop &&
              callback.table->invoke,
          "C pair result");
  require(*(int32_t *)callback.data == 1, "returned ownership");
  const uint64_t *descriptor = callback.table->descriptor;
  require(descriptor && descriptor[0] == 1, "method descriptor count");
  const struct string *key = (void *)(uintptr_t)descriptor[1];
  require(key && key->refs == INT32_MAX && key->length > 0 && key->data,
          "method descriptor key");
  callback = Pass(callback);
  require(*(int32_t *)callback.data == 1,
          "C pair argument and result ownership");
  callback = Stacked(1, 2, 3, 4, 5, callback, 6);
  require(callback.data && *(int32_t *)callback.data == 1,
          "C stacked pair argument and result");
  require(callback.table->invoke(callback.data, 40) == 42,
          "C invokes generated adapter");
  require(allocations == 1 && frees == 1 && releases == retains + 1,
          "C transferred receiver lifetime");
  callback = Empty();
  require(!callback.data && !callback.table, "canonical nil pair result");
  puts("Owned callable values: assignment, transfer, parameters, results, "
       "branches and cleanup pass");
  return 0;
}

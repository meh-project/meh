#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

static unsigned allocations, frees, retains, releases;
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
  require(size == 4, "fieldless allocation size");
  int32_t *p = calloc(1, size);
  require(p != NULL, "allocation");
  *p = 1;
  ++allocations;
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
  require(*(int32_t *)p == 0, "destroy final owner");
  ++frees;
  free((void *)p);
  CLOBBER();
}
void weak_nil(uintptr_t p) __asm__("mehfn.weakNil");
void weak_nil(uintptr_t p) { require(p != 0, "weak cleanup receiver"); }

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
extern int64_t Branch(bool) __asm__("callbacks.Branch");
struct test {
  const char *name;
  int64_t (*run)(void);
  unsigned allocations;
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
  const struct test tests[] = {{"local", Local, 1},
                               {"alias", Alias, 1},
                               {"replace", Replace, 2},
                               {"move", Move, 1},
                               {"share", Share, 1},
                               {"owned argument", OwnedArgument, 1},
                               {"borrowed temporary", BorrowedTemporary, 1},
                               {"borrowed local", BorrowedLocal, 1},
                               {"owned local", OwnedLocal, 1},
                               {"returned", Returned, 1},
                               {"taken", Taken, 1},
                               {"borrowed result", BorrowedResult, 1},
                               {"borrowed reassignment", BorrowedReassign, 2},
                               {"nil", Nil, 0},
                               {"loop", Loop, 4},
                               {"equality", Equality, 5},
                               {"discard", Discard, 2}};
  for (unsigned i = 0; i < sizeof tests / sizeof tests[0]; ++i) {
    allocations = frees = retains = releases = 0;
    int64_t result = tests[i].run();
    if (result != 42 || allocations != tests[i].allocations ||
        frees != allocations || releases != retains + allocations) {
      fprintf(stderr,
              "%s: result=%ld allocations=%u frees=%u retains=%u releases=%u\n",
              tests[i].name, result, allocations, frees, retains, releases);
      return 1;
    }
  }
  for (unsigned flag = 0; flag < 2; ++flag) {
    allocations = frees = retains = releases = 0;
    require(Branch(flag) == 42, "branch result");
    require(allocations == 1 && frees == 1 && releases == retains + 1,
            "branch ownership");
  }
  allocations = frees = retains = releases = 0;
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

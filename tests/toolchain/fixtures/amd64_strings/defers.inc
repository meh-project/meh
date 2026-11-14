/* C observes cleanup ordering independently of the compiler's ownership rules.
   The shared allocator quarantines freed objects and checks every live handle.
 */
static int64_t deferred_seen[64];
static unsigned deferred_used;
void DeferredMark(int64_t value) {
  if (deferred_used == 64)
    fail("defer trace overflow");
  deferred_seen[deferred_used++] = value;
  CLOBBER();
}
void DeferredDeath(int64_t value) { DeferredMark(100 + value); }
void DeferredObserve(const char *value) {
  if (!value || strcmp(value, "newvalue"))
    fail("defer late string binding");
  CLOBBER();
}
extern int64_t DeferredReturn(int64_t) __asm__("strings.DeferredReturn");
extern void DeferredConditional(int64_t) __asm__("strings.DeferredConditional");
extern int64_t
DeferredIterations(int64_t) __asm__("strings.DeferredIterations");
extern int64_t DeferredNested(void) __asm__("strings.DeferredNested");
extern double DeferredFloat(void) __asm__("strings.DeferredFloat");
extern struct text *DeferredOwned(void) __asm__("strings.DeferredOwned");
extern void DeferredLocals(int64_t) __asm__("strings.DeferredLocals");
extern void DeferredEachOwner(void) __asm__("strings.DeferredEachOwner");
extern void DeferredCallee(void) __asm__("strings.DeferredCallee");
extern bool DeferredRecordCheck(void) __asm__("strings.DeferredRecordCheck");
extern bool DeferredPairCheck(void) __asm__("strings.DeferredPairCheck");
static void deferred_trace(const int64_t *want, unsigned length) {
  if (deferred_used != length) {
    fprintf(stderr, "defer count %u, expected %u; trace:", deferred_used,
            length);
    for (unsigned i = 0; i < deferred_used; ++i)
      fprintf(stderr, " %" PRId64, deferred_seen[i]);
    fputc('\n', stderr);
    fail("defer trace length");
  }
  for (unsigned i = 0; i < length; ++i)
    if (deferred_seen[i] != want[i]) {
      fprintf(stderr, "defer entry %u: got %" PRId64 ", expected %" PRId64 "\n",
              i, deferred_seen[i], want[i]);
      fail("defer trace value");
    }
  deferred_used = 0;
}
extern void DeferredUnreached(bool) __asm__("strings.DeferredUnreached");
static void defer_controls(void) {
  if (DeferredReturn(0) != 7)
    fail("defer early return staging");
  deferred_trace((int64_t[]){10, 10}, 2);
  if (DeferredReturn(2) != 12)
    fail("defer return staging");
  deferred_trace((int64_t[]){13, 13}, 2);
  for (int64_t i = 0; i < 3; ++i) {
    DeferredConditional(i);
    if (i == 0)
      deferred_trace((int64_t[]){3}, 1);
    else
      deferred_trace((int64_t[]){3, i}, 2);
  }
  if (DeferredIterations(2) != 73)
    fail("defer break result");
  deferred_trace((int64_t[]){0, 1, 2}, 3);
  if (DeferredIterations(8) != 73)
    fail("defer iteration result");
  deferred_trace((int64_t[]){0, 1, 2, 3}, 4);
  if (DeferredNested() != 91)
    fail("defer nested return");
  deferred_trace((int64_t[]){20, 21, 10, 20, 21, 11}, 6);
  double zero = DeferredFloat();
  uint64_t bits;
  memcpy(&bits, &zero, sizeof bits);
  if (bits != UINT64_C(0x8000000000000000))
    fail("defer FP return staging");
  deferred_trace((int64_t[]){41}, 1);
  struct text *value = DeferredOwned();
  check_text(value, "oldvalue");
  str_release((uintptr_t)value);
  deferred_trace((int64_t[]){4, 7, 107}, 3);
  for (int64_t i = 0; i < 2; ++i) {
    DeferredLocals(i);
    deferred_trace((int64_t[]){3, 105, 109}, 3);
  }
  DeferredEachOwner();
  deferred_trace((int64_t[]){0, 100, 1, 101, 2, 102}, 6);
  DeferredCallee();
  deferred_trace((int64_t[]){23}, 1);
  if (!DeferredRecordCheck())
    fail("defer record return staging");
  deferred_trace((int64_t[]){2}, 1);
  DeferredUnreached(false);
  deferred_trace((int64_t[]){109, 6}, 2);
  DeferredUnreached(true);
  deferred_trace((int64_t[]){6, 9, 109}, 3);
  if (!DeferredPairCheck())
    fail("defer multiple return staging");
  deferred_trace((int64_t[]){8}, 1);
}

struct field_callable { uintptr_t data, table; };
struct callable_holder {
  int32_t refs;
  bool ready;
  struct field_callable callback;
  int64_t marker;
};
_Static_assert(sizeof(struct callable_holder) == 32 &&
               offsetof(struct callable_holder, callback) == 8 &&
               offsetof(struct callable_holder, marker) == 24, "callable class layout");
extern struct callable_holder *CallableFresh(void) __asm__("strings.CallableFresh");
extern void CallableDrop(struct callable_holder *) __asm__("strings.CallableDrop");
extern void CallableSet(struct callable_holder *, int64_t) __asm__("strings.CallableSet");
extern void CallableClear(struct callable_holder *) __asm__("strings.CallableClear");
extern int64_t CallableInvoke(struct callable_holder *, int64_t) __asm__("strings.CallableInvoke");
extern int64_t CallableFields(int64_t) __asm__("strings.CallableFields");
static struct callable_holder *callable_dying_owner;
static struct callable_holder *callable_destroying_owner;
static struct field_callable callable_old;
static unsigned callable_field_deaths;
static void callable_field_drop(uintptr_t value) {
  if (callable_destroying_owner) {
    struct callable_holder *owner = callable_destroying_owner;
    (void)index_of((uintptr_t)owner);
    if (owner->refs || owner->callback.data || owner->callback.table)
      fail("callable field teardown must clear both lanes before drop");
    callable_destroying_owner = NULL;
  }
  if (callable_dying_owner) {
    struct callable_holder *owner = callable_dying_owner;
    callable_dying_owner = NULL;
    if (!owner->callback.data || !owner->callback.table ||
        owner->callback.data == callable_old.data || owner->callback.table == callable_old.table ||
        CallableInvoke(owner, 32) != 42)
      fail("callable field replacement must publish both lanes before drop");
  }
  ++callable_field_deaths;
  raw_free(value);
  CLOBBER();
}
static int64_t callable_field_invoke(uintptr_t value, int64_t argument) {
  release(value, callable_field_drop);
  return argument + 100;
}
static const uintptr_t callable_field_table[] = {
    (uintptr_t)callable_field_drop, (uintptr_t)callable_field_invoke};
static void callable_field_controls(void) {
  unsigned allocated = count, released = freed;
  unsigned deaths = callable_field_deaths;
  struct callable_holder *owner = CallableFresh();
  if (owner->refs != 1 || owner->ready || owner->callback.data || owner->callback.table || owner->marker)
    fail("callable field canonical nil defaults");
  uintptr_t data = raw_alloc(8);
  *(int32_t *)data = 1;
  owner->callback = (struct field_callable){data, (uintptr_t)callable_field_table};
  if (CallableInvoke(owner, 1) != 101 || *(int32_t *)data != 1)
    fail("callable field public layout/borrowed read");
  callable_old = owner->callback; callable_dying_owner = owner;
  CallableSet(owner, 10);
  if (callable_dying_owner || callable_field_deaths != deaths + 1 || !owner->ready || owner->marker != 10)
    fail("callable field destruction/adjacent fields");
  CallableClear(owner);
  if (owner->callback.data || owner->callback.table)
    fail("callable field canonical nil replacement");
  CallableSet(owner, 12); CallableDrop(owner);
  owner = CallableFresh();
  data = raw_alloc(8); *(int32_t *)data = 1;
  owner->callback = (struct field_callable){data, (uintptr_t)callable_field_table};
  callable_destroying_owner = owner;
  CallableDrop(owner);
  if (callable_destroying_owner || callable_field_deaths != deaths + 2)
    fail("callable field teardown callback");
  size_t bytes = 0;
  for (unsigned j = allocated; j < count; ++j)
    bytes += sizes[j];
  if (count - allocated != 6 || freed - released != 6 || bytes != 112)
    fail("callable class destruction/allocation parity");
  const struct { unsigned allocations, bytes; } cases[] = {
      {2,48}, {2,48}, {2,48}, {3,64}, {4,112}};
  for (int64_t which = 0; which < 5; ++which) {
    allocated = count; released = freed;
    int64_t result = CallableFields(which);
    bytes = 0;
    for (unsigned j = allocated; j < count; ++j)
      bytes += sizes[j];
    if (result != 42 || count - allocated != cases[which].allocations ||
        freed - released != cases[which].allocations || bytes != cases[which].bytes) {
      fprintf(stderr, "callable field case %lld: result=%lld allocations=%u freed=%u bytes=%zu\n",
              (long long)which, (long long)result, count-allocated, freed-released, bytes);
      fail("callable field snapshots/temporary ownership/allocation parity");
    }
  }
}

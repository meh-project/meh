/* Public runtime weak entries are slot@0, target@8, next@16; no target retain. */
struct weak_entry { uintptr_t *slot; uintptr_t target; struct weak_entry *next; };
_Static_assert(sizeof(struct weak_entry) == 24, "weak registry layout");
static struct weak_entry *weak_head;
static uintptr_t weak_expected_slot, weak_expected_target, weak_expected_owner;
static void weak_slot_live(uintptr_t address) {
  for (unsigned i = 0; i < count; ++i)
    if (live[i] && value_kind[i] == 2 && address >= (uintptr_t)blocks[i] + 8 &&
        address + 8 <= (uintptr_t)blocks[i] + sizes[i])
      return;
  fail("weak slot outside live class storage");
}
static void weak_remove(uintptr_t *slot) {
  for (struct weak_entry **link = &weak_head; *link; link = &(*link)->next)
    if ((*link)->slot == slot) {
      struct weak_entry *old = *link;
      *link = old->next;
      raw_free((uintptr_t)old);
      return;
    }
}
void weak_store(uintptr_t, uintptr_t) __asm__("mehfn.weakStore");
void weak_store(uintptr_t address, uintptr_t target) {
  weak_slot_live(address);
  if (weak_expected_slot) {
    if (address != weak_expected_slot || target != weak_expected_target ||
        *(int32_t *)weak_expected_owner != 2 || *(int32_t *)target != 1)
      fail("weak store receiver hold/borrowed target ABI");
    weak_expected_slot = 0;
  }
  uintptr_t *slot = (void *)address;
  weak_remove(slot);
  if (target) {
    (void)index_of(target);
    struct weak_entry *entry = (void *)raw_alloc(24);
    entry->slot = slot; entry->target = target; entry->next = weak_head;
    weak_head = entry;
  }
  *slot = target;
  CLOBBER();
}
void weak_clear(uintptr_t) __asm__("mehfn.weakClear");
void weak_clear(uintptr_t address) {
  weak_slot_live(address);
  weak_remove((void *)address);
  CLOBBER();
}
static void weak_invalidate(uintptr_t target) {
  struct weak_entry **link = &weak_head;
  while (*link) {
    struct weak_entry *entry = *link;
    if (entry->target == target) {
      weak_slot_live((uintptr_t)entry->slot);
      *entry->slot = 0;
      *link = entry->next;
      raw_free((uintptr_t)entry);
    } else {
      link = &entry->next;
    }
  }
}
struct weak_target { int32_t refs; int64_t value; };
struct weak_owner { int32_t refs; struct weak_target *target, *other; };
struct weak_self { int32_t refs; struct weak_self *link; int64_t value; };
_Static_assert(sizeof(struct weak_owner) == 24 && offsetof(struct weak_owner, other) == 16,
               "weak owner field layout");
extern struct weak_owner *WeakFreshOwner(void) __asm__("strings.WeakFreshOwner");
extern struct weak_target *WeakFreshTarget(int64_t) __asm__("strings.WeakFreshTarget");
extern void WeakDropOwner(struct weak_owner *) __asm__("strings.WeakDropOwner");
extern void WeakDropTarget(struct weak_target *) __asm__("strings.WeakDropTarget");
extern void WeakSet(struct weak_owner *, struct weak_target *) __asm__("strings.WeakSet");
extern struct weak_target *WeakView(struct weak_owner *) __asm__("strings.WeakView");
extern struct weak_self *WeakFreshSelf(void) __asm__("strings.WeakFreshSelf");
extern void WeakDropSelf(struct weak_self *) __asm__("strings.WeakDropSelf");
extern uint64_t WeakCase(int64_t) __asm__("strings.WeakCase");
static struct weak_self *weak_deinit_owner;
static unsigned weak_deaths;
void WeakDeinit(int64_t value) {
  if (value != 7)
    fail("weak destructor value");
  if (weak_deinit_owner) {
    if (weak_deinit_owner->refs != INT32_MAX || weak_deinit_owner->link != weak_deinit_owner)
      fail("weak fields must remain live during user deinit");
    weak_deinit_owner = NULL;
  }
  ++weak_deaths;
  CLOBBER();
}
static void weak_controls(void) {
  unsigned allocated = count, released = freed;
  struct weak_owner *owner = WeakFreshOwner();
  struct weak_target *target = WeakFreshTarget(31);
  if (owner->refs != 1 || owner->target || owner->other || target->refs != 1)
    fail("weak C class defaults");
  weak_expected_slot = (uintptr_t)&owner->target;
  weak_expected_target = (uintptr_t)target; weak_expected_owner = (uintptr_t)owner;
  WeakSet(owner, target);
  if (weak_expected_slot)
    fail("missing runtime weak store");
  if (target->refs != 1 || owner->refs != 1 || owner->target != target)
    fail("weak store must borrow its target");
  struct weak_target *alias = WeakView(owner);
  if (alias != target || target->refs != 2)
    fail("weak read exported strong result");
  WeakDropTarget(target);
  if (alias->refs != 1 || owner->target != alias)
    fail("weak read must keep target alive");
  WeakDropTarget(alias);
  if (owner->target)
    fail("weak target invalidation");
  WeakSet(owner, NULL); WeakDropOwner(owner);
  if (count != allocated + 3 || freed != released + 3 || weak_head)
    fail("weak C owner/target allocation parity");
  struct weak_self *self = WeakFreshSelf();
  if (self->refs != 1 || self->link != self)
    fail("weak self reference must not retain");
  weak_deinit_owner = self;
  WeakDropSelf(self);
  if (weak_deinit_owner || weak_head)
    fail("weak self destructor tracking cleanup");
  const struct { unsigned allocations, bytes; } cases[] = {
      {3,64}, {7,152}, {3,64}, {3,64}, {3,64}, {4,96}, {3,56}, {7,176}, {4,80}};
  for (unsigned i = 0; i < sizeof cases / sizeof cases[0]; ++i) {
    allocated = count; released = freed;
    unsigned deaths = weak_deaths;
    uint64_t result = WeakCase(i);
    size_t bytes = 0;
    for (unsigned j = allocated; j < count; ++j)
      bytes += sizes[j];
    if (result || count - allocated != cases[i].allocations ||
        freed - released != cases[i].allocations || bytes != cases[i].bytes ||
        weak_head || weak_deaths - deaths != (i == 5)) {
      fprintf(stderr, "weak case %u: result=%llu allocations=%u freed=%u bytes=%zu\n",
              i, (unsigned long long)result, count-allocated, freed-released, bytes);
      fail("weak lifetime/allocation control");
    }
  }
}

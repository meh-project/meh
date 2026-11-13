void division_zero(uint64_t file, int64_t line) __asm__("mehfn.divZero");
void division_zero(uint64_t file, int64_t line) {
  (void)file;
  (void)line;
  fail("unexpected division by zero");
}
/* Appended to driver.c by the harness; shares its allocation ledger. */
struct scalar_list {
  int32_t refs;
  int64_t length, capacity;
  uint64_t *items;
};
uintptr_t list_new(int64_t count, uintptr_t items) __asm__("mehfn.listNew");
uintptr_t list_new(int64_t count, uintptr_t items) {
  struct scalar_list *p = (void *)raw_alloc(sizeof *p);
  value_kind[index_of((uintptr_t)p)] = 3;
  p->refs = 1;
  p->length = p->capacity = count;
  p->items = (void *)items;
  CLOBBER();
  return (uintptr_t)p;
}
void list_retain(uintptr_t p) __asm__("mehfn.listRetain");
void list_retain(uintptr_t p) {
  retain(p);
  CLOBBER();
}
void list_release(uintptr_t address,
                  uintptr_t callback) __asm__("mehfn.listRelease");
void list_release(uintptr_t address, uintptr_t callback) {
  callback_argument(address, 3);
  if (callback == (uintptr_t)str_release)
    fail("list callback must preserve wrapper identity");
  if (!address)
    return;
  struct scalar_list *p = (void *)address;
  if (p->refs == INT32_MAX)
    return;
  (void)index_of(address);
  if (p->refs <= 0)
    fail("list reference count");
  if (--p->refs == 0) {
    for (int64_t i = 0; callback && i < p->length; ++i) {
      uintptr_t value = (uintptr_t)p->items[i];
      p->items[i] = 0;
      bool saved_pending = in_list_callback;
      uintptr_t saved_value = expected_list_value;
      unsigned saved_kind = expected_list_kind;
      unsigned kind = value ? 1 : 0, block = count;
      for (unsigned j = 0; j < count; ++j)
        if (live[j] && (uintptr_t)blocks[j] == value) {
          block = j;
          kind = value_kind[j];
          break;
        }
      expected_list_value = value;
      expected_list_kind = kind;
      in_list_callback = true;
      ((void (*)(uintptr_t))callback)(value);
      if (kind && in_list_callback)
        fail("missing typed list callback");
      if (!kind && block < count && live[block])
        fail("list record box was not released");
      in_list_callback = saved_pending;
      expected_list_value = saved_value;
      expected_list_kind = saved_kind;
      ++list_callback_count;
    }
    raw_free((uintptr_t)p->items);

    raw_free(address);
  }
  CLOBBER();
}
void list_grow(uintptr_t address, int64_t length) __asm__("mehfn.listGrow");
void list_grow(uintptr_t address, int64_t length) {
  struct scalar_list *p = (void *)address;
  (void)index_of(address);
  int64_t capacity = p->capacity ? 2 * p->capacity : 4;
  while (capacity <= length)
    capacity *= 2;
  uint64_t *items = (void *)raw_alloc((uint64_t)capacity * 8);
  if (p->capacity)
    memcpy(items, p->items, (size_t)p->capacity * 8);
  raw_free((uintptr_t)p->items);
  p->items = items;
  p->capacity = capacity;
  CLOBBER();
}
struct scalar_list *CListView(struct scalar_list *p) { return p; }
static struct scalar_list *expected_list;
static int64_t expected_index;
void list_bounds(uintptr_t address, int64_t index) __asm__("mehfn.listBounds");
void list_bounds(uintptr_t address, int64_t index) {
  if (address != (uintptr_t)expected_list || index != expected_index)
    fail("list bounds arguments");
  _Exit(74);
}
static void check_list_bounds(void *pointer, int64_t length, bool packed) {
  for (unsigned i = 0; i < 3; ++i) {
    expected_list = i == 2 ? NULL : pointer;
    expected_index = i == 0 ? -1 : i == 1 ? length : 0;
    pid_t child = fork();
    if (child < 0)
      fail("list bounds fork");
    if (!child) {
      if (packed)
        (void)ByteAt((void *)expected_list, expected_index);
      else
        (void)ScalarListAt(expected_list, expected_index);
      _Exit(75);
    }
    int status = 0;
    if (waitpid(child, &status, 0) != child || !WIFEXITED(status) ||
        WEXITSTATUS(status) != 74)
      fail("list bounds control");
  }
}
extern struct scalar_list *ScalarSlice(struct scalar_list *, int64_t,
                                       int64_t) __asm__("strings.ScalarSlice");
static void scalar_list_controls(void) {
  static uint64_t words[2] = {17, 23};
  static struct scalar_list immortal = {INT32_MAX, 2, 2, words};
  if (ScalarListEcho(&immortal) != &immortal ||
      ScalarListAt(&immortal, 1) != 23 || immortal.refs != INT32_MAX)
    fail("immortal list ABI");

  if (ScalarListDefault() || ScalarListEcho(NULL))
    fail("nil list ABI");
  uint64_t *items = (void *)raw_alloc(16);
  items[0] = UINT64_C(0x8000000000000000);
  items[1] = 37;
  struct scalar_list *p = (void *)list_new(2, (uintptr_t)items);
  unsigned allocated = count;
  struct scalar_list *copy = ScalarSlice(p, 0, INT64_MAX);
  if (count != allocated + 2 || copy == p || copy->refs != 1 ||
      copy->length != 2 || copy->capacity != 2 || copy->items == p->items ||
      copy->items[0] != items[0] || copy->items[1] != 37 || p->refs != 1)
    fail("scalar slice C ABI/allocation");
  list_release((uintptr_t)copy, 0);
  allocated = count;
  copy = ScalarSlice(NULL, INT64_MIN, INT64_MAX);
  if (!copy || count != allocated + 2 || copy->length || copy->capacity ||
      copy->refs != 1)
    fail("nil scalar slice C ABI/allocation");
  list_release((uintptr_t)copy, 0);

  list_retain((uintptr_t)p);
  if (ScalarListEcho(p) != p || p->refs != 2 || ScalarListAt(p, 0) != INT64_MIN)
    fail("list scalar ABI");
  list_release((uintptr_t)p, 0);
  struct scalar_pair pair = ScalarListPair(p);
  if (pair.a != p || pair.n != 2 || p->refs != 2)
    fail("list tuple ABI");
  list_release((uintptr_t)pair.a, 0);
  const uint64_t bits[] = {0,
                           UINT64_C(0x8000000000000000),
                           UINT64_C(0x3ff199999999999a),
                           UINT64_C(0x7fefffffffffffff),
                           UINT64_C(0x7ff0000000000000),
                           UINT64_C(0x7ff8000000001234)};
  for (unsigned i = 0; i < sizeof bits / sizeof bits[0]; ++i) {
    p->items[0] = bits[i];
    double value = ScalarListFloatAt(p, 0);
    uint64_t actual;
    memcpy(&actual, &value, sizeof actual);
    if (actual != bits[i] || p->refs != 1)
      fail("list floating ABI");
  }
  check_list_bounds(p, p->length, false);
  list_release((uintptr_t)p, 0);
}
struct byte_storage {
  int32_t refs;
  unsigned char *items;
};
struct byte_list {
  int32_t refs;
  int64_t length, capacity;
  unsigned char *items;
  struct byte_storage *storage;
  uint64_t view;
};
_Static_assert(sizeof(struct byte_storage) == 16, "byte storage layout");
_Static_assert(sizeof(struct byte_list) == 48, "byte header layout");
_Static_assert(offsetof(struct byte_list, storage) == 32 &&
                   offsetof(struct byte_list, view) == 40,
               "byte private layout");
static struct byte_storage *storage_new(unsigned char *items) {
  struct byte_storage *s = (void *)raw_alloc(sizeof *s);
  s->refs = 1;
  s->items = items;
  return s;
}
static void storage_release(struct byte_storage *s) {
  if (!s)
    return;
  (void)index_of((uintptr_t)s);
  if (s->refs <= 0)
    fail("byte storage references");
  if (--s->refs == 0) {
    raw_free((uintptr_t)s->items);
    raw_free((uintptr_t)s);
  }
}
uintptr_t bytes_new(int64_t n) __asm__("mehfn.bytesNew");
uintptr_t bytes_new(int64_t n) {
  if (n < 0)
    n = 0;
  unsigned char *items = (void *)raw_alloc((uint64_t)n);
  memset(items, 0, (size_t)n);
  struct byte_storage *s = storage_new(items);
  struct byte_list *p = (void *)raw_alloc(sizeof *p);
  value_kind[index_of((uintptr_t)p)] = 3;
  p->refs = 1;
  p->length = p->capacity = n;
  p->items = items;
  p->storage = s;
  p->view = 0;
  CLOBBER();
  return (uintptr_t)p;
}
void bytes_release(uintptr_t address) __asm__("mehfn.bytesRelease");
void bytes_release(uintptr_t address) {
  callback_argument(address, 3);
  if (!address)
    return;
  struct byte_list *p = (void *)address;
  (void)index_of(address);
  if (p->refs <= 0)
    fail("byte list references");
  if (--p->refs == 0) {
    struct byte_storage *s = p->storage;
    raw_free(address);
    storage_release(s);
  }
  CLOBBER();
}
void bytes_append(uintptr_t address,
                  int64_t value) __asm__("mehfn.bytesAppend");
void bytes_append(uintptr_t address, int64_t value) {
  if (!address)
    return;
  struct byte_list *p = (void *)address;
  (void)index_of(address);
  if (p->length >= p->capacity) {
    int64_t capacity;
    if (p->view)
      capacity = p->capacity < 4 ? 4 : p->capacity;
    else
      capacity = p->capacity ? 2 * p->capacity : 4;
    while (capacity <= p->length)
      capacity *= 2;
    unsigned char *items = (void *)raw_alloc((uint64_t)capacity);
    size_t count = (size_t)(p->view ? p->length : p->capacity);
    if (count)
      memcpy(items, p->items, count);
    struct byte_storage *s = storage_new(items), *old = p->storage;
    p->items = items;
    p->storage = s;
    p->capacity = capacity;
    p->view = 0;
    storage_release(old);
  }
  p->items[p->length++] = (unsigned char)value;
  CLOBBER();
}
uintptr_t bytes_slice(uintptr_t address, int64_t start,
                      int64_t count) __asm__("mehfn.bytesSlice");
uintptr_t bytes_slice(uintptr_t address, int64_t start, int64_t count) {
  const struct byte_list *source = (const void *)address;
  if (!source || start < 0 || count <= 0 || start >= source->length)
    return bytes_new(0);
  if (count > source->length - start)
    count = source->length - start;
  struct byte_list *result = (void *)bytes_new(count);
  memcpy(result->items, source->items + start, (size_t)count);
  CLOBBER();
  return (uintptr_t)result;
}
extern struct byte_list *ByteSlice(struct byte_list *, int64_t,
                                   int64_t) __asm__("strings.ByteSlice");
struct byte_list *CByteView(struct byte_list *p) { return p; }
static void byte_list_controls(void) {
  unsigned allocated = count, released = freed;
  struct byte_list *empty = ByteNew();
  if (count - allocated != 3)
    fail("empty byte allocations");
  if (empty->length || empty->capacity || empty->refs != 1 ||
      empty->storage->refs != 1 || empty->view)
    fail("empty byte header");
  bytes_release((uintptr_t)empty);
  if (freed - released != 3)
    fail("empty byte releases");
  allocated = count;
  released = freed;
  struct byte_list *p = ByteLiteral();
  if (count - allocated != 5 || freed - released != 2)
    fail("byte literal allocations");
  if (p->length != 4 || p->capacity != 4 || p->refs != 1 ||
      p->storage->refs != 1 || memcmp(p->items, "\0\1\376\377", 4))
    fail("byte literal layout");
  allocated = count;
  struct byte_list *copy = ByteSlice(p, -9, INT64_MAX);
  if (count != allocated + 3 || copy == p || copy->refs != 1 ||
      copy->length != 4 || copy->capacity != 4 || copy->items == p->items ||
      memcmp(copy->items, p->items, 4) || copy->view ||
      copy->storage->refs != 1)
    fail("byte slice C ABI/allocation");
  copy->items[0] = 128;
  if (p->items[0] != 0)
    fail("byte slice independence");
  bytes_release((uintptr_t)copy);
  allocated = count;
  copy = ByteSlice(NULL, INT64_MIN, INT64_MAX);
  if (!copy || count != allocated + 3 || copy->length || copy->capacity ||
      copy->refs != 1)
    fail("nil byte slice C ABI/allocation");
  bytes_release((uintptr_t)copy);

  list_retain((uintptr_t)p);
  if (ByteEcho(p) != p || p->refs != 2)
    fail("byte echo ABI");
  bytes_release((uintptr_t)p);
  struct byte_pair pair = BytePair(p);
  if (pair.a != p || pair.b != p || p->refs != 3)
    fail("byte pair ABI");
  bytes_release((uintptr_t)pair.a);
  bytes_release((uintptr_t)pair.b);
  for (unsigned i = 0; i < 4; ++i) {
    const uint8_t expected[] = {0, 1, 254, 255};
    if (ByteAt(p, (int64_t)i) != expected[i])
      fail("packed byte ABI");
  }
  check_list_bounds(p, p->length, true);
  struct byte_list *view = (void *)raw_alloc(sizeof *view);
  view->refs = 1;
  view->length = view->capacity = 2;
  view->items = p->items + 1;
  view->storage = p->storage;
  ++view->storage->refs;
  view->view = 1;
  ByteSet(view, 0, 128);
  if (ByteAt(p, 1) != 128 || ByteAt(p, 2) != 254 || ByteAt(p, 3) != 255)
    fail("byte view store");
  allocated = count;
  released = freed;
  ByteAppend(view, 17);
  if (count - allocated != 2 || freed != released || view->refs != 1)
    fail("byte view allocation ownership");
  if (view->view || view->length != 3 || view->capacity != 4 ||
      view->items == p->items + 1 || p->storage->refs != 1 ||
      view->storage->refs != 1 || ByteAt(view, 2) != 17 || ByteAt(p, 2) != 254)
    fail("byte view growth");
  bytes_release((uintptr_t)p);
  if (ByteAt(view, 0) != 128 || ByteAt(view, 1) != 254 || ByteAt(view, 2) != 17)
    fail("detached view lifetime");
  bytes_release((uintptr_t)view);
  if (ByteEcho(NULL))
    fail("nil byte ABI");
}
static void string_list_controls(void) {
  struct text *a = (void *)make((const unsigned char *)"first", 5, NULL, 0);
  struct text *b = (void *)make((const unsigned char *)"second", 6, NULL, 0);
  uint64_t *items = (void *)raw_alloc(16);
  items[0] = (uintptr_t)a;
  items[1] = (uintptr_t)b;
  struct scalar_list *p = (void *)list_new(2, (uintptr_t)items);
  list_retain((uintptr_t)p);
  if (StringListEcho(p) != p || p->refs != 2)
    fail("string list pointer ABI");
  list_release((uintptr_t)p,
               0); /* The separate returned list owner is consumed. */
  struct text *value = StringListAt(p, 0);
  if (value != a || a->refs != 2 || p->refs != 1)
    fail("string list indexed owner");
  str_release((uintptr_t)value);
  value = ErrorListAt(p, 1);
  if (value != b || b->refs != 2)
    fail("error list indexed owner");
  str_release((uintptr_t)value);
  struct pair pair = StringListPair(p);
  if (pair.a != a || pair.b != b || a->refs != 2 || b->refs != 2)
    fail("string list tuple ABI");
  str_release((uintptr_t)pair.a);
  str_release((uintptr_t)pair.b);
  /* C owns this header; dispose its two element owners explicitly. Source
     lists separately exercise generated element callbacks and their ABI. */
  str_release((uintptr_t)a);
  str_release((uintptr_t)b);
  list_release((uintptr_t)p, 0);
}
extern void GlobalListSet(int64_t) __asm__("strings.GlobalListSet");
extern struct scalar_list *GlobalListGet(void) __asm__("strings.GlobalListGet");
extern void GlobalListClear(void) __asm__("strings.GlobalListClear");
extern uint64_t GlobalLists(void) __asm__("strings.GlobalLists");
static void global_list_controls(void) {
  if (GlobalListGet())
    fail("cold nil list global");
  unsigned before = count, before_freed = freed;
  GlobalListSet(40);
  struct scalar_list *kept = GlobalListGet();
  if (!kept || kept->refs != 2 || kept->length != 2 || kept->items[0] != 40 ||
      kept->items[1] != 41)
    fail("global list C export lifetime");
  GlobalListSet(90);
  if (kept->refs != 1 || kept->items[0] != 40)
    fail("replaced list global owner");
  GlobalListClear();
  if (GlobalListGet())
    fail("cleared list global");
  list_release((uintptr_t)kept, 0);
  if (count != before + 4 || freed != before_freed + 4)
    fail("global list allocation/free parity");
  unsigned before_deaths = list_deaths;
  int64_t before_sum = list_death_sum;
  uint64_t result = GlobalLists();
  if (result) {
    fprintf(stderr, "global lists: %llu\n", (unsigned long long)result);
    fail("global list semantics");
  }
  if (list_deaths != before_deaths + 2 || list_death_sum != before_sum + 30)
    fail("global managed-list teardown");
}

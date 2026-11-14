/* The public map ABI passes entry-slot addresses to release callbacks. */
struct test_map {
  int32_t refs;
  int64_t key_size, value_size;
  int32_t string_keys;
  int64_t length, capacity;
  uint64_t *hashes;
  unsigned char *keys, *values;
  void (*release_key)(uintptr_t), (*release_value)(uintptr_t);
};
static void map_field_release(uintptr_t address);
_Static_assert(sizeof(struct test_map) == 88, "map layout");
_Static_assert(offsetof(struct test_map, release_value) == 80,
               "map callback layout");
static struct test_map *map_checked(uintptr_t address) {
  if (!address)
    _Exit(75);
  (void)index_of(address);
  return (void *)address;
}
int64_t map_iter(uintptr_t, uintptr_t, uintptr_t, uintptr_t)
    __asm__("mehfn.mapIter");
int64_t map_iter(uintptr_t address, uintptr_t cursor, uintptr_t key,
                 uintptr_t value) {
  if (!address)
    return 0;
  struct test_map *p = map_checked(address);
  int64_t *index = (void *)cursor;
  for (int64_t i = *index; i < p->capacity; ++i)
    if (p->hashes[i] && p->hashes[i] != UINT64_MAX) {
      memcpy((void *)key, p->keys + i * p->key_size, (size_t)p->key_size);
      memcpy((void *)value, p->values + i * p->value_size,
             (size_t)p->value_size);
      *index = i + 1;
      CLOBBER();
      return 1;
    }
  CLOBBER();
  return 0;
}
static uint64_t map_hash(struct test_map *p, const void *key) {
  const unsigned char *bytes = key;
  int64_t length = p->key_size;
  if (p->string_keys) {
    const struct text *s = *(const struct text *const *)key;
    bytes = s->data;
    length = s->length;
  }
  uint64_t result = UINT64_C(1469598103934665603);
  for (int64_t i = 0; i < length; ++i)
    result = (result ^ bytes[i]) * UINT64_C(1099511628211);
  return result + 1;
}
static bool map_equal(struct test_map *p, const void *a, const void *b) {
  if (!p->string_keys)
    return memcmp(a, b, (size_t)p->key_size) == 0;
  const struct text *left = *(const struct text *const *)a,
                    *right = *(const struct text *const *)b;
  return left->length == right->length &&
         memcmp(left->data, right->data, (size_t)left->length) == 0;
}
static void map_arrays(struct test_map *p, int64_t capacity) {
  p->capacity = capacity;
  p->hashes = (void *)raw_alloc((uint64_t)capacity * 8);
  memset(p->hashes, 0, (size_t)capacity * 8);
  p->keys = (void *)raw_alloc((uint64_t)(capacity * p->key_size));
  p->values = (void *)raw_alloc((uint64_t)(capacity * p->value_size));
}
uintptr_t map_new(int64_t, int64_t, int64_t, uintptr_t,
                  uintptr_t) __asm__("mehfn.mapNew");
uintptr_t map_new(int64_t key_size, int64_t value_size, int64_t strings,
                  uintptr_t kr, uintptr_t vr) {
  if ((key_size != 1 && key_size != 8) ||
      (value_size != 1 && value_size != 8) || (strings != 0 && strings != 1))
    fail("map constructor ABI");
  struct test_map *p = (void *)raw_alloc(sizeof *p);
  value_kind[index_of((uintptr_t)p)] = 4;
  memset(p, 0, sizeof *p);
  p->refs = 1;
  p->key_size = key_size;
  p->value_size = value_size;
  p->string_keys = (int32_t)strings;
  p->release_key = (void (*)(uintptr_t))kr;
  p->release_value = (void (*)(uintptr_t))vr;
  map_arrays(p, 16);
  CLOBBER();
  return (uintptr_t)p;
}
static void map_grow(struct test_map *p) {
  uint64_t *hashes = p->hashes;
  unsigned char *keys = p->keys, *values = p->values;
  int64_t old_capacity = p->capacity;
  map_arrays(p, old_capacity * 2);
  for (int64_t i = 0; i < old_capacity; ++i)
    if (hashes[i] && hashes[i] != UINT64_MAX) {
      uint64_t slot = hashes[i] & (uint64_t)(p->capacity - 1);
      while (p->hashes[slot])
        slot = (slot + 1) & (uint64_t)(p->capacity - 1);
      p->hashes[slot] = hashes[i];
      memcpy(p->keys + slot * (uint64_t)p->key_size, keys + i * p->key_size,
             (size_t)p->key_size);
      memcpy(p->values + slot * (uint64_t)p->value_size,
             values + i * p->value_size, (size_t)p->value_size);
    }
  raw_free((uintptr_t)hashes);
  raw_free((uintptr_t)keys);
  raw_free((uintptr_t)values);
}
static int64_t map_find(struct test_map *p, const void *key, uint64_t hash,
                        int64_t *empty) {
  uint64_t slot = hash & (uint64_t)(p->capacity - 1);
  *empty = -1;
  for (int64_t probes = 0; probes < p->capacity; ++probes) {
    uint64_t present = p->hashes[slot];
    if (!present) {
      if (*empty < 0)
        *empty = (int64_t)slot;
      return -1;
    }
    if (present == UINT64_MAX) {
      if (*empty < 0)
        *empty = (int64_t)slot;
    } else if (present == hash &&
               map_equal(p, p->keys + slot * (uint64_t)p->key_size, key))
      return (int64_t)slot;
    slot = (slot + 1) & (uint64_t)(p->capacity - 1);
  }
  return -1;
}
void map_set(uintptr_t, uintptr_t, uintptr_t) __asm__("mehfn.mapSet");
void map_set(uintptr_t address, uintptr_t key, uintptr_t value) {
  struct test_map *p = map_checked(address);
  if (p->length * 2 >= p->capacity)
    map_grow(p);
  uint64_t hash = map_hash(p, (void *)key);
  int64_t empty;
  int64_t slot = map_find(p, (void *)key, hash, &empty);
  if (slot >= 0) {
    if (p->release_value)
      p->release_value((uintptr_t)(p->values + slot * p->value_size));
    if (p->release_key)
      p->release_key((uintptr_t)(p->keys + slot * p->key_size));
  } else {
    slot = empty;
    if (slot < 0)
      fail("map probe capacity");
    ++p->length;
  }
  p->hashes[slot] = hash;
  memcpy(p->keys + slot * p->key_size, (void *)key, (size_t)p->key_size);
  memcpy(p->values + slot * p->value_size, (void *)value,
         (size_t)p->value_size);
  CLOBBER();
}
int64_t map_get(uintptr_t, uintptr_t, uintptr_t) __asm__("mehfn.mapGet");
int64_t map_get(uintptr_t address, uintptr_t key, uintptr_t result) {
  struct test_map *p = map_checked(address);
  int64_t empty;
  int64_t slot = map_find(p, (void *)key, map_hash(p, (void *)key), &empty);
  if (slot >= 0)
    memcpy((void *)result, p->values + slot * p->value_size,
           (size_t)p->value_size);
  else
    memset((void *)result, 0, (size_t)p->value_size);
  CLOBBER();
  return slot >= 0;
}
void map_delete(uintptr_t, uintptr_t) __asm__("mehfn.mapDelete");
void map_delete(uintptr_t address, uintptr_t key) {
  struct test_map *p = map_checked(address);
  int64_t empty;
  int64_t slot = map_find(p, (void *)key, map_hash(p, (void *)key), &empty);
  if (slot >= 0) {
    if (p->release_key)
      p->release_key((uintptr_t)(p->keys + slot * p->key_size));
    if (p->release_value)
      p->release_value((uintptr_t)(p->values + slot * p->value_size));
    p->hashes[slot] = UINT64_MAX;
    --p->length;
  }
  CLOBBER();
}
int64_t map_len(uintptr_t) __asm__("mehfn.mapLen");
int64_t map_len(uintptr_t address) {
  int64_t result = map_checked(address)->length;
  CLOBBER();
  return result;
}
void map_retain(uintptr_t) __asm__("mehfn.mapRetain");
void map_retain(uintptr_t address) {
  retain(address);
  CLOBBER();
}
void map_release(uintptr_t) __asm__("mehfn.mapRelease");
void map_release(uintptr_t address) {
  callback_argument(address, 4);
  map_field_release(address);
  if (address) {
    struct test_map *p = map_checked(address);
    if (p->refs <= 0)
      fail("map reference count");
    if (--p->refs == 0) {
      for (int64_t i = 0; i < p->capacity; ++i)
        if (p->hashes[i] && p->hashes[i] != UINT64_MAX) {
          if (p->release_key)
            p->release_key((uintptr_t)(p->keys + i * p->key_size));
          if (p->release_value)
            p->release_value((uintptr_t)(p->values + i * p->value_size));
        }
      raw_free((uintptr_t)p->hashes);
      raw_free((uintptr_t)p->keys);
      raw_free((uintptr_t)p->values);
      raw_free(address);
    }
  }
  CLOBBER();
}
extern uint64_t Maps(void) __asm__("strings.Maps");
extern struct test_map *MapFresh(void) __asm__("strings.MapFresh");
extern struct test_map *MapEcho(struct test_map *) __asm__("strings.MapEcho");
extern struct text *MapLookup(struct test_map *,
                              struct text *) __asm__("strings.MapLookup");
extern double MapFloat(double, double) __asm__("strings.MapFloat");
extern uint64_t MapWidths(void) __asm__("strings.MapWidths");
extern uint64_t MapBorrowed(void) __asm__("strings.MapBorrowed");
extern uint64_t MapForeign(void) __asm__("strings.MapForeign");
static void map_controls(void) {
  extern uint64_t MapLoops(void) __asm__("strings.MapLoops");
  uint64_t loop_result = MapLoops();
  if (loop_result) {
    fprintf(stderr, "map loops: %llu\n", (unsigned long long)loop_result);
    fail("map iteration semantics");
  }
  unsigned before_borrow = count, freed_borrow = freed;
  if (MapBorrowed())
    fail("C borrowed map temporary result");
  if (count != before_borrow + 4 || freed != freed_borrow + 4)
    fail("C borrowed map result ownership");
  if (MapForeign())
    fail("C map argument cleanup");
  const uint64_t bits[] = {UINT64_C(0),
                           UINT64_C(0x8000000000000000),
                           UINT64_C(0x7ff0000000000000),
                           UINT64_C(0xfff0000000000000),
                           UINT64_C(0x7ff8000000000042),
                           UINT64_C(0x7ff0000000000042),
                           UINT64_C(1)};
  for (unsigned i = 0; i < sizeof bits / sizeof bits[0]; ++i) {
    double value, key;
    memcpy(&value, &bits[i], 8);
    memcpy(&key, &bits[(i + 1) % (sizeof bits / sizeof bits[0])], 8);
    double output = MapFloat(value, key);
    uint64_t actual;
    memcpy(&actual, &output, 8);
    if (actual != bits[i])
      fail("map floating payload");
  }
  if (MapWidths())
    fail("map integer/float32 storage widths");

  struct test_map *p = MapFresh();
  if (p->refs != 1 || p->length || p->capacity != 16 || p->key_size != 8 ||
      p->value_size != 8 || !p->string_keys || !p->release_key ||
      !p->release_value)
    fail("map header/callback ABI");
  if (MapEcho(p) != p || p->refs != 2)
    fail("map result ownership");
  map_release((uintptr_t)p);
  struct text *key = (void *)make((const unsigned char *)"key", 3, NULL, 0);
  struct text *value = (void *)make((const unsigned char *)"value", 5, NULL, 0);
  map_set((uintptr_t)p, (uintptr_t)&key, (uintptr_t)&value);
  struct text *found = MapLookup(p, key);
  if (found != value || found->refs != 2 || p->refs != 1)
    fail("map lookup ownership");
  str_release((uintptr_t)found);
  map_release((uintptr_t)p);
  uint64_t result = Maps();
  if (result) {
    fprintf(stderr, "maps: %llu\n", (unsigned long long)result);
    fail("map semantics");
  }
}
struct test_map *CMapView(struct test_map *p) {
  if (!p || p->refs != 1)
    fail("borrowed map temporary argument");
  CLOBBER();
  return p;
}
int64_t CMapCheck(struct test_map *p, int64_t tag) {
  if (!p || p->refs != 1 || tag != 7)
    fail("held map C argument");
  struct text key = {INT32_MAX, (const unsigned char *)"value", 0, 5};
  struct text *key_pointer = &key, *value = NULL;
  if (!map_get((uintptr_t)p, (uintptr_t)&key_pointer, (uintptr_t)&value) ||
      !value || value->length != 8 || memcmp(value->data, "oldvalue", 8))
    fail("C argument receiver snapshot");
  CLOBBER();
  return tag;
}

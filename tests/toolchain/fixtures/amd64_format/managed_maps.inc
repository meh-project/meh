#include <math.h>
struct managed_map_item {
  int32_t references;
  int64_t value;
};
#define MANAGED_MAP_API(prefix, symbol)                                        \
  extern uintptr_t prefix##Fresh(void) __asm__(symbol ".ManagedMapFresh");     \
  extern struct managed_map_item *prefix##Read(uintptr_t) __asm__(             \
      symbol ".ManagedMapRead");                                               \
  extern void prefix##Drop(uintptr_t) __asm__(symbol ".ManagedMapDrop");       \
  extern void prefix##ItemDrop(struct managed_map_item *) __asm__(             \
      symbol ".ManagedMapItemDrop");                                           \
  extern int64_t prefix##Values(void) __asm__(symbol ".ManagedMapValues");    \
  extern int64_t prefix##Integer(int64_t, int64_t, int64_t)                    \
      __asm__(symbol ".MapCompoundInt");                                    \
  extern uint64_t prefix##Unsigned(int64_t, uint64_t, uint64_t)                \
      __asm__(symbol ".MapCompoundUint");                                   \
  extern double prefix##Floating(int64_t, double, double)                     \
      __asm__(symbol ".MapCompoundFloat");

MANAGED_MAP_API(NativeManagedMap, "formatprobe");
MANAGED_MAP_API(ReferenceManagedMap, "mehfn");
#undef MANAGED_MAP_API
static int64_t managed_map_sum;
static unsigned managed_map_deaths;
static const int32_t *compound_owner, *compound_key, *compound_value;
void CompoundRemember(uint64_t owner, uint64_t key, uint64_t value) {
  compound_owner = (const void *)(uintptr_t)owner;
  compound_key = (const void *)(uintptr_t)key;
  compound_value = (const void *)(uintptr_t)value;
}
void CompoundObserve(void) {
  if (!compound_owner || !compound_key || !compound_value ||
      *compound_owner != 4 || *compound_key != 3 || *compound_value != 3) {
    fprintf(stderr, "compound references: map=%d key=%d value=%d\n",
            compound_owner ? *compound_owner : -1,
            compound_key ? *compound_key : -1,
            compound_value ? *compound_value : -1);
    abort();
  }
}
void ManagedMapDeath(int64_t value) {
  managed_map_sum += value;
  ++managed_map_deaths;
}
struct managed_map_api {
  uintptr_t (*fresh)(void);
  struct managed_map_item *(*read)(uintptr_t);
  void (*drop)(uintptr_t);
  void (*item_drop)(struct managed_map_item *);
  int64_t (*values)(void);
  int64_t (*integer)(int64_t, int64_t, int64_t);
  uint64_t (*unsigned_integer)(int64_t, uint64_t, uint64_t);
  double (*floating)(int64_t, double, double);
};
#define MANAGED_MAP_VALUE(prefix)                                              \
  {prefix##Fresh, prefix##Read, prefix##Drop, prefix##ItemDrop, prefix##Values, \
   prefix##Integer, prefix##Unsigned, prefix##Floating}
static void map_compound_controls(const struct managed_map_api *api) {
  for (int operation = 0; operation < 10; ++operation) {
    const int64_t left = INT64_MIN + 19;
    const int64_t right = operation >= 8 ? 5 : 37;
    uint64_t expected = 0;
    switch (operation) {
    case 0: expected = (uint64_t)left + (uint64_t)right; break;
    case 1: expected = (uint64_t)left - (uint64_t)right; break;
    case 2: expected = (uint64_t)left * (uint64_t)right; break;
    case 3: expected = (uint64_t)(left / right); break;
    case 4: expected = (uint64_t)(left % right); break;
    case 5: expected = (uint64_t)left & (uint64_t)right; break;
    case 6: expected = (uint64_t)left | (uint64_t)right; break;
    case 7: expected = (uint64_t)left ^ (uint64_t)right; break;
    case 8: expected = (uint64_t)left << right; break;
    case 9: expected = (uint64_t)(left >> right); break;
    }
    if ((uint64_t)api->integer(operation, left, right) != expected) {
      fprintf(stderr, "signed map compound operation %d failed\n", operation);
      abort();
    }
  }
  for (int operation = 0; operation < 4; ++operation) {
    const uint64_t left = UINT64_MAX - 11, right = 37;
    const uint64_t expected = operation == 0 ? left + right :
        operation == 1 ? left / right : operation == 2 ? left % right : left >> right;
    if (api->unsigned_integer(operation, left, right) != expected)
      abort();
  }
  const double pairs[][2] = {{1.25, -3.5}, {-0.0, 2.0},
                             {INFINITY, -INFINITY}, {NAN, 1.0}};
  for (unsigned i = 0; i < sizeof pairs / sizeof pairs[0]; ++i) {
    for (int operation = 0; operation < 4; ++operation) {
      double left = pairs[i][0], right = pairs[i][1];
      double expected = operation == 0 ? left + right : operation == 1 ? left - right :
          operation == 2 ? left * right : left / right;
      double result = api->floating(operation, left, right);
      if (isnan(expected) ? !isnan(result) :
          result != expected || (result == 0 && !!signbit(result) != !!signbit(expected)))
        abort();
    }
  }
}
static void managed_map_controls(void) {
  const struct managed_map_api apis[] = {
      MANAGED_MAP_VALUE(NativeManagedMap),
      MANAGED_MAP_VALUE(ReferenceManagedMap)};
  for (unsigned i = 0; i < 2; ++i) {
    const struct managed_map_api *api = &apis[i];
    map_compound_controls(api);
    unsigned deaths = managed_map_deaths;
    int64_t sum = managed_map_sum;
    uintptr_t map = api->fresh();
    struct managed_map_item *item = api->read(map);
    if (!item || item->value != 10 || item->references != 2)
      abort();
    api->drop(map);
    if (item->references != 1 || managed_map_deaths != deaths)
      abort();
    api->item_drop(item);
    if (managed_map_deaths != deaths + 1 || managed_map_sum != sum + 10)
      abort();
    if (api->values() || managed_map_deaths != deaths + 8 ||
        managed_map_sum != sum + 38)
      abort();
  }
}
#undef MANAGED_MAP_VALUE

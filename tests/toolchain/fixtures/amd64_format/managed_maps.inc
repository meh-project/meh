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
  extern int64_t prefix##Values(void) __asm__(symbol ".ManagedMapValues");

MANAGED_MAP_API(NativeManagedMap, "formatprobe");
MANAGED_MAP_API(ReferenceManagedMap, "mehfn");
#undef MANAGED_MAP_API
static int64_t managed_map_sum;
static unsigned managed_map_deaths;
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
};
#define MANAGED_MAP_VALUE(prefix)                                              \
  {prefix##Fresh, prefix##Read, prefix##Drop, prefix##ItemDrop, prefix##Values}
static void managed_map_controls(void) {
  const struct managed_map_api apis[] = {
      MANAGED_MAP_VALUE(NativeManagedMap),
      MANAGED_MAP_VALUE(ReferenceManagedMap)};
  for (unsigned i = 0; i < 2; ++i) {
    const struct managed_map_api *api = &apis[i];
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

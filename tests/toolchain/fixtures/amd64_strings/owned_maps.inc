struct map_field_owner { int32_t refs; struct test_map *values; int64_t tag; };
_Static_assert(sizeof(struct map_field_owner) == 24, "map class storage");
_Static_assert(offsetof(struct map_field_owner, values) == 8, "map field offset");
extern struct map_field_owner *MapFieldFresh(void) __asm__("strings.MapFieldFresh");
extern void MapFieldDrop(struct map_field_owner *) __asm__("strings.MapFieldDrop");
extern struct test_map *MapFieldView(struct map_field_owner *) __asm__("strings.MapFieldView");
extern void MapFieldSet(struct map_field_owner *, struct test_map *) __asm__("strings.MapFieldSet");
extern uint64_t OwnedMapFields(void) __asm__("strings.OwnedMapFields");
static struct map_field_owner *map_watched_owner;
static struct test_map *map_watched_old, *map_expected_new;
static void map_field_release(uintptr_t address) {
  if (!map_watched_old || address != (uintptr_t)map_watched_old)
    return;
  map_watched_old = NULL;
  struct test_map *current = MapFieldView(map_watched_owner);
  if (current != map_expected_new || current->refs != 3 || map_watched_owner->refs != 2)
    fail("map field publication before release re-entry");
  map_release((uintptr_t)current);
}
static void owned_map_controls(void) {
  struct map_field_owner *owner = MapFieldFresh();
  if (!owner || owner->refs != 1 || owner->values || owner->tag)
    fail("default map field storage");
  struct test_map *old = MapFresh(), *next = MapFresh();
  MapFieldSet(owner, old);
  if (old->refs != 2 || owner->refs != 1)
    fail("borrowed map field store");
  unsigned old_index = index_of((uintptr_t)old);
  map_release((uintptr_t)old);
  map_watched_owner = owner; map_watched_old = old; map_expected_new = next;
  MapFieldSet(owner, next);
  if (map_watched_old || live[old_index] || next->refs != 2 || owner->refs != 1)
    fail("map field replacement lifetime");
  struct test_map *view = MapFieldView(owner);
  if (view != next || view->refs != 3)
    fail("map field returned ownership");
  MapFieldDrop(owner);
  if (view->refs != 2)
    fail("class destructor map field release");
  map_release((uintptr_t)view); map_release((uintptr_t)next);
  unsigned callbacks = list_callback_count;
  uint64_t result = OwnedMapFields();
  if (result) {
    fprintf(stderr, "owned map fields: %llu\n", (unsigned long long)result);
    fail("owned map field/value semantics");
  }
  if (list_callback_count <= callbacks)
    fail("missing map/record list cleanup callbacks");
}

#define MAP_ANY_DECL(prefix,symbol) \
extern uintptr_t prefix##Storage(void) __asm__(symbol "AnyMapStorage"); \
extern struct any_control_value prefix##Lookup(uintptr_t,uintptr_t) __asm__(symbol "AnyMapLookup"); \
extern _Bool prefix##Present(uintptr_t,uintptr_t) __asm__(symbol "AnyMapPresent"); \
extern void prefix##Store(uintptr_t,uintptr_t,struct any_control_value) __asm__(symbol "AnyMapStore"); \
extern void prefix##Delete(uintptr_t,uintptr_t) __asm__(symbol "AnyMapDelete"); \
extern struct any_control_value prefix##Iterate(uintptr_t,uintptr_t) __asm__(symbol "AnyMapIterate"); \
extern struct any_control_value prefix##IterateRetire(void) __asm__(symbol "AnyMapIterateRetire"); \
extern void prefix##StorageDrop(uintptr_t) __asm__(symbol "AnyMapStorageDrop")
MAP_ANY_DECL(native_map_any,"formatprobe.");
MAP_ANY_DECL(reference_map_any,"mehfn.");
struct map_any_api {
  uintptr_t (*storage)(void);
  struct any_control_value (*lookup)(uintptr_t,uintptr_t);
  _Bool (*present)(uintptr_t,uintptr_t);
  void (*store)(uintptr_t,uintptr_t,struct any_control_value), (*remove)(uintptr_t,uintptr_t);
  struct any_control_value (*iterate)(uintptr_t,uintptr_t);
  struct any_control_value (*retire)(void);
  void (*drop)(uintptr_t);
};
#define MAP_ANY_API(prefix) { prefix##Storage,prefix##Lookup,prefix##Present,prefix##Store,prefix##Delete,prefix##Iterate,prefix##IterateRetire,prefix##StorageDrop }
static void map_any_controls(void) {
  const struct map_any_api apis[]={MAP_ANY_API(native_map_any),MAP_ANY_API(reference_map_any)};
  const struct any_control_api boxes[]={ANY_VALUE_API(native_any),ANY_VALUE_API(reference_any)};
  for (unsigned i=0;i<2;++i) {
    const struct map_any_api *api=&apis[i];
    uintptr_t map=api->storage();
    if (!map || *(const int32_t *)map!=1 || *(const int64_t *)(map+8)!=8 || *(const int64_t *)(map+16)!=16) abort();
    const char *names[]={"integer","item","text","nil","missing"};
    uintptr_t keys[5]; for (unsigned k=0;k<5;++k) keys[k]=environment_string((uintptr_t)names[k]);
    for (unsigned k=0;k<5;++k) if (api->present(map,keys[k])!=(k<4)) abort();
    struct any_control_value value=api->lookup(map,keys[0]);
    if (!value.data || *(const int32_t *)value.data!=2) abort();
    api->remove(map,keys[0]);
    if (*(const int64_t *)any_payload(value,"int64")!=29 || api->present(map,keys[0])) abort();
    any_drop_checked(&boxes[i],value);
    unsigned deaths=any_value_deaths; int64_t sum=any_value_death_sum;
    value=api->lookup(map,keys[1]);
    if (!value.data || *(const int32_t *)value.data!=2) abort();
    api->store(map,keys[1],(struct any_control_value){0,0});
    if (any_value_deaths!=deaths || ((const struct managed_map_item *)*(const uintptr_t *)any_payload(value,NULL))->value!=97) abort();
    any_drop_checked(&boxes[i],value);
    if (any_value_deaths!=deaths+1 || any_value_death_sum!=sum+97) abort();
    value=api->lookup(map,keys[3]); if (value.data || value.table) abort();
    value=api->lookup(map,keys[4]); if (value.data || value.table) abort();
    value=api->iterate(map,keys[2]);
    if (!value.data || *(const int32_t *)value.data!=2) abort();
    api->drop(map);
    const struct metadata_text *text=(const void *)*(const uintptr_t *)any_payload(value,"string");
    if (!text || text->references!=1 || text->length!=6 || memcmp(text->data,"chosen",6)) abort();
    any_drop_checked(&boxes[i],value);
    deaths=any_value_deaths; sum=any_value_death_sum;
    value=api->retire();
    if (any_value_deaths!=deaths || ((const struct managed_map_item *)*(const uintptr_t *)any_payload(value,NULL))->value!=97) abort();
    any_drop_checked(&boxes[i],value);
    if (any_value_deaths!=deaths+1 || any_value_death_sum!=sum+97) abort();
    for (unsigned k=0;k<5;++k) environment_drop(keys[k]);
  }
}

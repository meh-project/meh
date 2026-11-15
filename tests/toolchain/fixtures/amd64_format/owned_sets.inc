struct owned_set_header {
 int32_t refs; int64_t key_size; int32_t string_keys;
 int64_t count,capacity; uint64_t *hashes; uintptr_t *keys; uintptr_t release_key;
};
#define OWNED_SET_DECL(prefix,symbol) \
extern uintptr_t prefix##Key(int64_t) __asm__(symbol "OwnedSetKey"); \
extern void prefix##KeyDrop(uintptr_t) __asm__(symbol "OwnedSetKeyDrop"); \
extern uintptr_t prefix##Fresh(uintptr_t) __asm__(symbol "OwnedSetFresh"); \
extern uintptr_t prefix##Echo(uintptr_t) __asm__(symbol "OwnedSetEcho"); \
extern int64_t prefix##Count(uintptr_t) __asm__(symbol "OwnedSetCount"); \
extern void prefix##Add(uintptr_t,uintptr_t) __asm__(symbol "OwnedSetAdd"); \
extern _Bool prefix##Has(uintptr_t,uintptr_t) __asm__(symbol "OwnedSetHas"); \
extern void prefix##Delete(uintptr_t,uintptr_t) __asm__(symbol "OwnedSetDelete"); \
extern void prefix##Drop(uintptr_t) __asm__(symbol "OwnedSetDrop"); \
extern struct any_control_value prefix##Box(uintptr_t) __asm__(symbol "OwnedSetBox"); \
extern uintptr_t prefix##GlobalView(void) __asm__(symbol "OwnedSetGlobalView"); \
extern void prefix##GlobalClear(void) __asm__(symbol "OwnedSetGlobalClear"); \
extern int64_t prefix##Controls(int64_t) __asm__(symbol "OwnedSetControls")
OWNED_SET_DECL(native_set,"formatprobe.");
OWNED_SET_DECL(reference_set,"mehfn.");
struct owned_set_api {
 uintptr_t (*key)(int64_t); void (*key_drop)(uintptr_t);
 uintptr_t (*fresh)(uintptr_t); uintptr_t (*echo)(uintptr_t); int64_t (*count)(uintptr_t);
 void (*add)(uintptr_t,uintptr_t); _Bool (*has)(uintptr_t,uintptr_t);
 void (*delete_key)(uintptr_t,uintptr_t); void (*drop)(uintptr_t);
 struct any_control_value (*box)(uintptr_t); void (*drop_any)(struct any_control_value);
 uintptr_t (*global_view)(void); void (*global_clear)(void);
 int64_t (*controls)(int64_t);
};
#define OWNED_SET_API(prefix,any) {prefix##Key,prefix##KeyDrop,prefix##Fresh,prefix##Echo,prefix##Count,prefix##Add,prefix##Has,prefix##Delete,prefix##Drop,prefix##Box,any##Drop,prefix##GlobalView,prefix##GlobalClear,prefix##Controls}
static void owned_set_controls(void) {
 const struct owned_set_api apis[]={OWNED_SET_API(native_set,native_any),OWNED_SET_API(reference_set,reference_any)};
 for(unsigned a=0;a<2;++a) {
  const struct owned_set_api *api=&apis[a];
  struct owned_set_header *global=(void *)api->global_view();
  if(!global || global->refs!=1 || global->count) abort();
  api->global_clear(); if(api->global_view()) abort();
  struct runtime_leak_stats before=runtime_leak_stats(3);
  uintptr_t key=api->key(731),value=api->fresh(key);
  struct owned_set_header *header=(void *)value;
  if(sizeof *header!=64 || header->refs!=1 || header->key_size!=8 || header->string_keys!=1 || header->count!=1 || !header->release_key || *(int32_t *)key!=2) abort();
  unsigned members=0;
  for(int64_t i=0;i<header->capacity;++i) if(header->hashes[i] && header->hashes[i]!=UINT64_MAX) { if(header->keys[i]!=key) abort(); ++members; }
  if(members!=1 || !api->has(value,key) || api->count(value)!=1) abort();
  uintptr_t alias=api->echo(value); if(alias!=value || header->refs!=2) abort();
  struct any_control_value boxed=api->box(value);
  if(header->refs!=3 || *(uintptr_t *)(boxed.data+24)!=value) abort();
  api->drop_any(boxed); if(header->refs!=2) abort();
  api->delete_key(value,key);
  if(api->count(alias)!=0 || *(int32_t *)key!=1 || api->has(alias,key)) abort();
  api->add(alias,key); api->add(value,key);
  if(api->count(value)!=1 || *(int32_t *)key!=2) abort();
  api->drop(alias); if(header->refs!=1) abort();
  api->drop(value); if(*(int32_t *)key!=1) abort(); api->key_drop(key);
  struct runtime_leak_stats after=runtime_leak_stats(3);
  if(after.count!=before.count || after.bytes!=before.bytes) { fprintf(stderr,"set API leak %u: %lld\n",a,(long long)(after.count-before.count)); abort(); }
  for(int64_t kind=0;kind<8;++kind) {
   int64_t result=api->controls(kind);
   if(result) { fprintf(stderr,"owned sets %u/%lld: result=%lld\n",a,(long long)kind,(long long)result); abort(); }
   after=runtime_leak_stats(3);
   if(after.count!=before.count || after.bytes!=before.bytes) { fprintf(stderr,"set control leak %u/%lld: %lld\n",a,(long long)kind,(long long)(after.count-before.count)); abort(); }
  }
 }
}

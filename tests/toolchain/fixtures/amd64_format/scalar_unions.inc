/* Scalar unions retain the source pointer ABI, including at C boundaries.
   Check bytes independently of the native/LLVM arm loaders. */
#define UNION_DECL(prefix, symbol) \
extern uintptr_t prefix##New(uint64_t) __asm__(symbol "UnionFromBits"); \
extern uint64_t prefix##Bits(uintptr_t) __asm__(symbol "UnionBits"); \
extern double prefix##Real(uintptr_t) __asm__(symbol "UnionReal"); \
extern uintptr_t prefix##Copy(uintptr_t) __asm__(symbol "UnionCopy"); \
extern void prefix##Drop(uintptr_t) __asm__(symbol "UnionDrop"); \
extern uintptr_t prefix##Freed(void) __asm__(symbol "UnionFreed"); \
extern struct any_control_value prefix##Any(uint64_t) __asm__(symbol "UnionAny"); \
extern int64_t prefix##Checks(void) __asm__(symbol "UnionLocalChecks")
UNION_DECL(native_union,"formatprobe.");
UNION_DECL(reference_union,"mehfn.");
struct union_pair { uintptr_t first, second; };
extern struct union_pair native_unionPair(uint64_t) __asm__("formatprobe.UnionPair");
extern struct union_pair reference_unionPair(uint64_t) __asm__("mehfn.UnionPair");
static _Bool union_storage_freed(uintptr_t address) {
  uintptr_t probes[128]; unsigned count=0; _Bool found=0;
  while(count<sizeof probes/sizeof probes[0]) {
    uintptr_t value=buffer_alloc(8); probes[count++]=value;
    if(value==address) { found=1; break; }
  }
  while(count) buffer_raw_free(probes[--count]);
  return found;
}
static void scalar_union_controls(void) {
  const struct {
    uintptr_t (*make)(uint64_t), (*copy)(uintptr_t);
    uint64_t (*bits)(uintptr_t); double (*real)(uintptr_t);
    void (*drop)(uintptr_t); int64_t (*checks)(void);
    struct union_pair (*pair)(uint64_t);
    uintptr_t (*freed)(void); struct any_control_value (*any)(uint64_t);
  } apis[]={
    {native_unionNew,native_unionCopy,native_unionBits,native_unionReal,native_unionDrop,native_unionChecks,native_unionPair,native_unionFreed,native_unionAny},
    {reference_unionNew,reference_unionCopy,reference_unionBits,reference_unionReal,reference_unionDrop,reference_unionChecks,reference_unionPair,reference_unionFreed,reference_unionAny}
  };
  const uint64_t patterns[]={0,UINT64_C(0x8000000000000000),UINT64_C(0x3ff0000000000000),UINT64_C(0x7ff0000000000000),UINT64_C(0xfff0000000000000),UINT64_C(0x7ff8000000000021),UINT64_MAX};
  for(unsigned i=0;i<sizeof apis/sizeof apis[0];++i) {
    int64_t result=apis[i].checks();
    if(result) { fprintf(stderr,"scalar union API %u check %lld failed\n",i,(long long)result); abort(); }
    for(unsigned k=0;k<sizeof patterns/sizeof patterns[0];++k) {
      uintptr_t first=apis[i].make(patterns[k]), second=apis[i].copy(first);
      if(!first || !second || first==second || *(uint64_t *)first!=patterns[k] || *(uint64_t *)second!=patterns[k] || apis[i].bits(first)!=patterns[k]) abort();
      double real=apis[i].real(first); uint64_t bits; memcpy(&bits,&real,sizeof bits);
      if(bits!=patterns[k]) abort();
      apis[i].drop(first); if(!union_storage_freed(first) || *(uint64_t *)second!=patterns[k]) abort();
      apis[i].drop(second); if(!union_storage_freed(second)) abort();
    }
    if(!union_storage_freed(apis[i].freed())) abort();
    struct any_control_value boxed=apis[i].any(71);
    uintptr_t payload=*(uintptr_t *)any_payload(boxed,0);
    if(!payload || *(uint64_t *)payload!=71) abort();
    native_anyDrop(boxed);
    if(!any_box_released(boxed.data) || !union_storage_freed(payload)) abort();
    struct union_pair pair=apis[i].pair(59);

    if(!pair.first || !pair.second || pair.first==pair.second || *(uint64_t *)pair.first!=59 || *(uint64_t *)pair.second!=60) abort();
    apis[i].drop(pair.first); apis[i].drop(pair.second);
    if(!union_storage_freed(pair.first) || !union_storage_freed(pair.second)) abort();
  }
  uintptr_t cross=reference_unionNew(83), copy=native_unionCopy(cross);
  reference_unionDrop(cross);
  if(!union_storage_freed(cross) || native_unionBits(copy)!=83) abort();
  reference_unionDrop(copy); if(!union_storage_freed(copy)) abort();
  /* A live raw block
 must not pass the release probe. */
  uintptr_t live=buffer_alloc(8);
  if(union_storage_freed(live)) abort();
  buffer_raw_free(live);
}

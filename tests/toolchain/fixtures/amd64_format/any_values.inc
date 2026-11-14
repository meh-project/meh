struct any_control_value { uintptr_t data, table; };
#define ANY_VALUE_DECL(prefix, symbol) \
extern struct any_control_value prefix##Integer(int64_t) __asm__(symbol "AnyInteger"); \
extern struct any_control_value prefix##Unsigned(uint64_t) __asm__(symbol "AnyUnsigned"); \
extern struct any_control_value prefix##Floating(double) __asm__(symbol "AnyFloating"); \
extern struct any_control_value prefix##Boolean(_Bool) __asm__(symbol "AnyBoolean"); \
extern struct any_control_value prefix##Width(int64_t) __asm__(symbol "AnyWidth"); \
extern struct any_control_value prefix##Text(uintptr_t) __asm__(symbol "AnyText"); \
extern struct any_control_value prefix##Pass(struct any_control_value) __asm__(symbol "AnyPass"); \
extern struct any_control_value prefix##Borrow(struct any_control_value) __asm__(symbol "AnyBorrow"); \
extern struct any_control_value prefix##BorrowAlias(struct any_control_value) __asm__(symbol "AnyBorrowAlias"); \
extern void prefix##BorrowTemporary(void) __asm__(symbol "AnyBorrowTemporary"); \
extern struct any_control_value prefix##Nil(void) __asm__(symbol "AnyNil"); \
extern struct any_control_value prefix##NilItem(void) __asm__(symbol "AnyNilItem"); \
extern void prefix##Drop(struct any_control_value) __asm__(symbol "AnyDrop"); \
extern void prefix##GlobalSet(struct any_control_value) __asm__(symbol "AnyGlobalSet"); \
extern struct any_control_value prefix##GlobalGet(void) __asm__(symbol "AnyGlobalGet"); \
extern void prefix##GlobalClear(void) __asm__(symbol "AnyGlobalClear"); \
extern struct any_control_value prefix##Alias(void) __asm__(symbol "AnyAlias"); \
extern struct any_control_value prefix##Field(void) __asm__(symbol "AnyField"); \
extern struct any_control_value prefix##Item(void) __asm__(symbol "AnyItem"); \
extern struct any_control_value prefix##Record(void) __asm__(symbol "AnyRecord"); \
extern struct any_control_value prefix##List(void) __asm__(symbol "AnyList"); \
extern struct any_control_value prefix##Map(void) __asm__(symbol "AnyMap"); \
extern struct any_control_value prefix##Reader(void) __asm__(symbol "AnyReader"); \
extern struct any_control_value prefix##Function(void) __asm__(symbol "AnyFunction"); \
extern uintptr_t prefix##HolderNew(void) __asm__(symbol "AnyHolderNew"); \
extern struct any_control_value prefix##HolderGet(uintptr_t) __asm__(symbol "AnyHolderGet"); \
extern void prefix##HolderReplace(uintptr_t) __asm__(symbol "AnyHolderReplace"); \
extern void prefix##HolderDrop(uintptr_t) __asm__(symbol "AnyHolderDrop")
ANY_VALUE_DECL(native_any, "formatprobe.");
ANY_VALUE_DECL(reference_any, "mehfn.");
extern struct any_control_value native_anyStack(int64_t,int64_t,int64_t,int64_t,int64_t,struct any_control_value,int64_t) __asm__("formatprobe.AnyStack");
/* The LLVM reference is a private Meh definition, whose aggregate parameter
   is flattened by LLVM. The native library export is called with the public
   C aggregate ABI, including SysV rollback when only R9 remains available. */
extern struct any_control_value reference_anyStackWords(int64_t,int64_t,int64_t,int64_t,int64_t,uintptr_t,uintptr_t,int64_t) __asm__("mehfn.AnyStack");
struct any_control_api {
  struct any_control_value (*integer)(int64_t), (*unsigned_value)(uint64_t), (*floating)(double), (*boolean)(_Bool), (*text)(uintptr_t);
  struct any_control_value (*width)(int64_t);
  struct any_control_value (*pass)(struct any_control_value), (*borrow)(struct any_control_value);
  struct any_control_value (*borrow_alias)(struct any_control_value), (*nil)(void), (*nil_item)(void);
  void (*borrow_temporary)(void);
  void (*drop)(struct any_control_value), (*set)(struct any_control_value);
  struct any_control_value (*get)(void);
  void (*clear)(void);
  struct any_control_value (*alias)(void), (*field)(void), (*item)(void), (*record)(void), (*list)(void), (*map)(void), (*reader)(void), (*function)(void);
  uintptr_t (*holder_new)(void);
  struct any_control_value (*holder_get)(uintptr_t);
  void (*holder_replace)(uintptr_t), (*holder_drop)(uintptr_t);
};
#define ANY_VALUE_API(prefix) \
 {prefix##Integer,prefix##Unsigned,prefix##Floating,prefix##Boolean,prefix##Text,prefix##Width, \
  prefix##Pass,prefix##Borrow,prefix##BorrowAlias,prefix##Nil,prefix##NilItem,prefix##BorrowTemporary,prefix##Drop,prefix##GlobalSet,prefix##GlobalGet,prefix##GlobalClear, \
  prefix##Alias,prefix##Field,prefix##Item,prefix##Record,prefix##List,prefix##Map,prefix##Reader,prefix##Function, \
  prefix##HolderNew,prefix##HolderGet,prefix##HolderReplace,prefix##HolderDrop}
static unsigned any_value_deaths;
static int64_t any_value_death_sum;
void AnyValueDeath(int64_t value) { ++any_value_deaths; any_value_death_sum+=value; }
static uintptr_t any_payload(struct any_control_value value, const char *identity) {
  if (!value.data || !value.table || *(const int32_t *)value.data!=1) abort();
  const uintptr_t *table=(const void *)value.table;
  const struct metadata_text *name=(const void *)table[1];
  if (!table[0] || !name || !name->length || (identity &&
      (name->length!=strlen(identity) || memcmp(name->data,identity,name->length)))) abort();
  return value.data+24;
}
static _Bool any_box_released(uintptr_t box) {
  /* LLVM can free ownership-tracking records after freeing the box. Drain
     the size class while keeping every probe live: an unfreed box cannot
     be reissued. The managed leak ledger does not track this raw storage. */
  uintptr_t probes[128]; unsigned count=0; _Bool found=0;
  while (count<sizeof probes/sizeof probes[0]) {
    uintptr_t value=buffer_alloc(32); probes[count++]=value;
    if (value==box) { found=1; break; }
  }
  while (count) buffer_raw_free(probes[--count]);
  return found;
}
static void any_omit_free(uintptr_t box) { (void)box; }
static void any_drop_checked(const struct any_control_api *api,struct any_control_value value) {
  api->drop(value);
  if (!any_box_released(value.data)) { fprintf(stderr,"any box was not freed\n"); abort(); }
}
static void any_value_controls(void) {
  const struct any_control_api apis[]={ANY_VALUE_API(native_any),ANY_VALUE_API(reference_any)};
  for (unsigned i=0; i<sizeof apis/sizeof apis[0]; ++i) {
    const struct any_control_api *api=&apis[i];
    const int64_t integers[]={INT64_MIN,-1,0,INT64_MAX};
    for (unsigned k=0;k<sizeof integers/sizeof integers[0];++k) {
      struct any_control_value value=api->integer(integers[k]);
      if (*(const int64_t *)any_payload(value,"int64")!=integers[k]) abort();
      value=api->pass(value);
      if (*(const int64_t *)any_payload(value,"int64")!=integers[k]) abort();
      value=i ? reference_anyStackWords(1,2,3,4,5,value.data,value.table,6) : native_anyStack(1,2,3,4,5,value,6);
      if (*(const int64_t *)any_payload(value,"int64")!=integers[k]) abort();
      struct any_control_value held=api->borrow(value);
      if (held.data!=value.data || held.table!=value.table || *(const int32_t *)value.data!=2) abort();
      api->drop(held);
      if (*(const int32_t *)value.data!=1) abort();
      held=api->borrow_alias(value);
      if (held.data!=value.data || held.table!=value.table || *(const int32_t *)value.data!=1) abort();
      any_drop_checked(api,value);
    }
    struct any_control_value value=api->unsigned_value(UINT64_MAX);
    if (*(const uint64_t *)any_payload(value,"uint64")!=UINT64_MAX) abort();
    any_drop_checked(api,value);
    unsigned temporary_deaths=any_value_deaths; int64_t temporary_sum=any_value_death_sum;
    api->borrow_temporary();
    if (any_value_deaths!=temporary_deaths+1 || any_value_death_sum!=temporary_sum+83) abort();
    for (int kind=0;kind<4;++kind) {
      value=api->width(kind);
      const void *payload=(const void *)any_payload(value,kind==0 ? "int8" : kind==1 ? "uint8" : "float32");
      if (kind<2 ? *(const int64_t *)payload!=(kind==0 ? 128 : 256) :
          *(const double *)payload!=(kind==2 ? 16777217.0 : (double)(float)16777217.0)) abort();
      any_drop_checked(api,value);
    }
    const double numbers[]={-0.0,1.25,INFINITY,NAN};
    for (unsigned k=0;k<sizeof numbers/sizeof numbers[0];++k) {
      value=api->floating(numbers[k]);
      double actual=*(const double *)any_payload(value,"float64");
      if (isnan(numbers[k]) ? !isnan(actual) : memcmp(&actual,&numbers[k],sizeof actual)) abort();
      any_drop_checked(api,value);
    }
    for (unsigned k=0;k<2;++k) {
      value=api->boolean(k);
      if (*(const unsigned char *)any_payload(value,"bool")!=k) abort();
      any_drop_checked(api,value);
    }
    value=api->text(environment_string((uintptr_t)"chosen"));
    const struct metadata_text *text=(const void *)*(const uintptr_t *)any_payload(value,"string");
    if (!text || text->references!=1 || text->length!=6 || memcmp(text->data,"chosen",6)) abort();
    any_drop_checked(api,value);
    value=api->alias();
    if (*(const int64_t *)any_payload(value,"int64")!=23) abort();
    any_drop_checked(api,value);
    value=api->field();
    text=(const void *)*(const uintptr_t *)any_payload(value,"string");
    if (!text || text->references!=1 || text->length!=6 || memcmp(text->data,"chosen",6)) abort();
    any_drop_checked(api,value);
    uintptr_t holder=api->holder_new();
    struct any_control_value held=api->holder_get(holder);
    if (!holder || *(const int32_t *)holder!=1 || *(const int32_t *)held.data!=2) abort();
    api->holder_replace(holder);
    if (*(const int64_t *)any_payload(held,"int64")!=17 || any_box_released(held.data)) abort();
    any_drop_checked(api,held);
    value=api->holder_get(holder);
    if (*(const int32_t *)value.data!=2) abort();
    api->holder_drop(holder);
    text=(const void *)*(const uintptr_t *)any_payload(value,"string");
    if (!text || text->references!=1 || text->length!=6 || memcmp(text->data,"chosen",6)) abort();
    any_drop_checked(api,value);
    value=api->integer(59); api->set(value); value=api->get();
    if (*(const int32_t *)value.data!=2) abort();
    api->clear();
    if (*(const int64_t *)any_payload(value,"int64")!=59) abort();
    any_drop_checked(api,value);
    unsigned deaths=any_value_deaths; int64_t sum=any_value_death_sum;
    value=api->item();
    const struct managed_map_item *item=(const void *)*(const uintptr_t *)any_payload(value,NULL);
    if (!item || item->references!=1 || item->value!=31) abort();
    any_drop_checked(api,value);
    if (any_value_deaths!=deaths+1 || any_value_death_sum!=sum+31) abort();
    value=api->record();
    const struct { int64_t value; const struct metadata_text *text; } *record=(const void *)*(const uintptr_t *)any_payload(value,NULL);
    if (!record || record->value!=41 || !record->text || record->text->references!=1 || record->text->length!=6) abort();
    any_drop_checked(api,value);
    value=api->list();
    const uint64_t *list=(const void *)*(const uintptr_t *)any_payload(value,"list:int64");
    if (!list || *(const int32_t *)list!=1 || list[1]!=2 || ((const int64_t *)(uintptr_t)list[3])[1]!=7) abort();
    any_drop_checked(api,value);
    value=api->map();
    if (!*(const uintptr_t *)any_payload(value,"map:string:string")) abort();
    any_drop_checked(api,value);
    value=api->reader();
    const struct any_control_value *view=(const void *)any_payload(value,NULL);
    item=(const void *)view->data;
    if (!item || !view->table || item->references!=1 || item->value!=43) abort();
    any_drop_checked(api,value);
    if (any_value_deaths!=deaths+2 || any_value_death_sum!=sum+74) abort();
    value=api->function();
    view=(const void *)any_payload(value,NULL);
    const uintptr_t *table=(const void *)view->table;
    if (!view->data || !table || ((int64_t (*)(uintptr_t,int64_t))table[1])(view->data,11)!=17) abort();
    any_drop_checked(api,value);
    api->drop((struct any_control_value){0,0});
    value=api->nil(); if (value.data || value.table) abort();
    value=api->nil_item();
    if (*(const uintptr_t *)any_payload(value,NULL) || *(const uintptr_t *)(value.data+16)) abort();
    any_drop_checked(api,value);
    value=api->integer(79);
    const uintptr_t *original=(const void *)value.table;
    const uintptr_t no_free[]={ (uintptr_t)any_omit_free, original[1] };
    value.table=(uintptr_t)no_free;
    api->drop(value);
    if (any_box_released(value.data)) { fprintf(stderr,"missing any box free was not detected\n"); abort(); }
    buffer_raw_free(value.data);
  }
}

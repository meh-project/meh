struct pair_list_header { int32_t refs; int64_t length,capacity; uintptr_t *items; };
#define PAIR_LIST_DECL(prefix,symbol) \
extern uintptr_t prefix##New(void) __asm__(symbol "PairAnyNew"); \
extern struct any_control_value prefix##Get(uintptr_t,int64_t) __asm__(symbol "PairAnyGet"); \
extern uintptr_t prefix##Copy(uintptr_t) __asm__(symbol "PairAnyCopy"); \
extern void prefix##Replace(uintptr_t,int64_t,struct any_control_value) __asm__(symbol "PairAnyReplace"); \
extern void prefix##Append(uintptr_t,struct any_control_value) __asm__(symbol "PairAnyAppend"); \
extern void prefix##Implicit(uintptr_t,int64_t) __asm__(symbol "PairAnyImplicit"); \
extern int64_t prefix##Count(uintptr_t) __asm__(symbol "PairAnyCount"); \
extern void prefix##Drop(uintptr_t) __asm__(symbol "PairAnyDrop"); \
extern int64_t prefix##Kinds(void) __asm__(symbol "PairKindsControl")
PAIR_LIST_DECL(native_pairlist,"formatprobe.");
PAIR_LIST_DECL(reference_pairlist,"mehfn.");
struct pair_list_api {
 uintptr_t (*create)(void); struct any_control_value (*get)(uintptr_t,int64_t);
 uintptr_t (*copy)(uintptr_t); void (*replace)(uintptr_t,int64_t,struct any_control_value);
 void (*append)(uintptr_t,struct any_control_value); void (*implicit)(uintptr_t,int64_t);
 int64_t (*count)(uintptr_t); void (*drop)(uintptr_t); int64_t (*kinds)(void);
 struct any_control_value (*integer)(int64_t); void (*drop_any)(struct any_control_value);
};
#define PAIR_LIST_API(prefix,any) {prefix##New,prefix##Get,prefix##Copy,prefix##Replace,prefix##Append,prefix##Implicit,prefix##Count,prefix##Drop,prefix##Kinds,any##Integer,any##Drop}
static void pair_cell_freed(uintptr_t cell) {
 uintptr_t probes[128]; unsigned count=0; _Bool found=0;
 while(count<128) { uintptr_t p=buffer_alloc(16); probes[count++]=p; if(p==cell) { found=1; break; } }
 while(count) buffer_raw_free(probes[--count]);
 if(!found) { fprintf(stderr,"interface list cell leaked\n"); abort(); }
}
static void pair_list_controls(void) {
 const struct pair_list_api apis[]={PAIR_LIST_API(native_pairlist,native_any),PAIR_LIST_API(reference_pairlist,reference_any)};
 for(unsigned a=0;a<2;++a) {
  const struct pair_list_api *api=&apis[a]; unsigned deaths=any_value_deaths; int64_t death_sum=any_value_death_sum;
  uintptr_t list=api->create(),clone=api->copy(list);
  struct pair_list_header *h=(void *)list,*c=(void *)clone;
  if(h->refs!=1 || c->refs!=1 || h->length!=3 || c->length!=3 || api->count(list)!=2) abort();
  uintptr_t cells[6];
  for(unsigned i=0;i<3;++i) {
   cells[i]=h->items[i]; cells[i+3]=c->items[i];
   if(!cells[i] || !cells[i+3] || cells[i]==cells[i+3] || memcmp((void *)cells[i],(void *)cells[i+3],16)) abort();
  }
  const struct any_control_value *nil=(const void *)cells[2]; if(nil->data || nil->table) abort();
  struct any_control_value held=api->get(list,1);
  if(held.data!=((struct any_control_value *)cells[1])->data || *(int32_t *)held.data!=3) abort();
  uintptr_t item=*(uintptr_t *)(held.data+24); if(*(int64_t *)(item+8)!=91) abort();
  api->replace(list,1,api->integer(23)); pair_cell_freed(cells[1]);
  if(any_value_deaths!=deaths || *(int32_t *)held.data!=2) abort();
  api->drop(clone); for(unsigned i=3;i<6;++i) pair_cell_freed(cells[i]);
  if(any_value_deaths!=deaths || *(int32_t *)held.data!=1) abort();
  api->drop_any(held); if(any_value_deaths!=deaths+1) abort();
  api->append(list,api->integer(101)); api->implicit(list,5000);
  if(h->length!=5 || api->count(list)!=4) abort();
  struct any_control_value first=api->get(list,0),last=api->get(list,4);
  if(*(int64_t *)(first.data+24)!=5001 || *(int64_t *)(last.data+24)!=5000) abort();
  api->drop_any(first); api->drop_any(last);
  uintptr_t final_cells[5]; memcpy(final_cells,h->items,sizeof final_cells);
  api->drop(list); for(unsigned i=0;i<5;++i) pair_cell_freed(final_cells[i]);
  if(api->kinds()!=0 || any_value_deaths!=deaths+2 || any_value_death_sum-death_sum!=186) abort();
 }
}

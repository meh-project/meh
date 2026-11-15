#include <stdbool.h>
uintptr_t collection_args[4],collection_kinds[4],collection_initial[4],collection_output[4],collection_result;
extern void run_collection(uintptr_t);
#ifdef COLLECTION_LLVM
#define COLLECTION_SYMBOL(public,private) "mehfn." #private
#else
#define COLLECTION_SYMBOL(public,private) "collection." #public
#endif
extern uint64_t HashBytes(uintptr_t,int64_t) __asm__(COLLECTION_SYMBOL(HashBytes,hashBytes));
extern uint64_t MapHash(uintptr_t,uintptr_t) __asm__(COLLECTION_SYMBOL(MapHash,mapHash));
extern bool MapKeysEqual(uintptr_t,uintptr_t,uintptr_t) __asm__(COLLECTION_SYMBOL(MapKeysEqual,mapKeysEqual));
extern void MapSet(uintptr_t,uintptr_t,uintptr_t) __asm__(COLLECTION_SYMBOL(MapSet,mapSet));
extern int64_t MapGet(uintptr_t,uintptr_t,uintptr_t) __asm__(COLLECTION_SYMBOL(MapGet,mapGet));
extern void MapDelete(uintptr_t,uintptr_t) __asm__(COLLECTION_SYMBOL(MapDelete,mapDelete));
extern int64_t MapIter(uintptr_t,uintptr_t,uintptr_t,uintptr_t) __asm__(COLLECTION_SYMBOL(MapIter,mapIter));
extern uint64_t SetHash(uintptr_t,uintptr_t) __asm__(COLLECTION_SYMBOL(SetHash,setHash));
extern bool SetKeysEqual(uintptr_t,uintptr_t,uintptr_t) __asm__(COLLECTION_SYMBOL(SetKeysEqual,setKeysEqual));
extern void SetAdd(uintptr_t,uintptr_t) __asm__(COLLECTION_SYMBOL(SetAdd,setAdd));
extern int64_t SetHas(uintptr_t,uintptr_t) __asm__(COLLECTION_SYMBOL(SetHas,setHas));
extern void SetDelete(uintptr_t,uintptr_t) __asm__(COLLECTION_SYMBOL(SetDelete,setDelete));
extern int64_t SetIter(uintptr_t,uintptr_t,uintptr_t) __asm__(COLLECTION_SYMBOL(SetIter,setIter));
int collection_needs_move(void) {
#ifdef COLLECTION_LLVM
 return 0;
#else
 return migrations==0;
#endif
}
void unexpected_collection(uintptr_t value) { (void)value; fail("unexpected collection dependency"); }
void map_grow(uintptr_t value) __asm__("mehfn.mapGrow");
void map_grow(uintptr_t value) { unexpected_collection(value); }
void set_grow(uintptr_t value) __asm__("mehfn.setGrow");
void set_grow(uintptr_t value) { unexpected_collection(value); }
void map_nil(uintptr_t value) __asm__("mehfn.mapNilDeref");
void map_nil(uintptr_t value) { unexpected_collection(value); }
void trap_write(uintptr_t value) __asm__("mehfn.trapWrite");
void trap_write(uintptr_t value) { unexpected_collection(value); }
void runtime_abort(void) __asm__("mehfn.runtimeAbort");
void runtime_abort(void) { fail("unexpected runtime abort"); }
void str_release(uintptr_t value) __asm__("mehfn.strRelease");
void str_release(uintptr_t value) { unexpected_collection(value); }
static uint64_t raw_hash(uint64_t key) {
 uint64_t hash=UINT64_C(1469598103934665603);
 for(unsigned i=0;i<8;++i) { hash^=((unsigned char *)&key)[i]; hash*=UINT64_C(1099511628211); }
 return hash;
}
int main(void) {
 const uintptr_t targets[]={(uintptr_t)HashBytes,(uintptr_t)MapHash,(uintptr_t)SetHash,(uintptr_t)MapKeysEqual,(uintptr_t)MapKeysEqual,(uintptr_t)SetKeysEqual,(uintptr_t)SetKeysEqual,(uintptr_t)MapSet,(uintptr_t)MapGet,(uintptr_t)MapDelete,(uintptr_t)MapIter,(uintptr_t)SetAdd,(uintptr_t)SetHas,(uintptr_t)SetDelete,(uintptr_t)SetIter,(uintptr_t)MapKeysEqual,(uintptr_t)SetKeysEqual,(uintptr_t)MapGet,(uintptr_t)SetHas};
 unsigned failures=0;
 for(unsigned op=0;op<sizeof targets/sizeof targets[0];++op) {
  uint64_t hashes[16]={0},keys[16]={0},values[16]={0},key=7,other=8;
  uint64_t hash=raw_hash(key)+1; unsigned index=hash&15;
  hashes[index]=hash; keys[index]=key;
  uintptr_t map[]={1,8,8,0,1,16,(uintptr_t)hashes,(uintptr_t)keys,(uintptr_t)values,0,0};
  uintptr_t set[]={1,8,0,1,16,(uintptr_t)hashes,(uintptr_t)keys,0};
  capacity=65536; active=malloc(capacity); if(!active) fail("stack allocation");
  moving_top=(uintptr_t)active+capacity; moving_bait=moving_top-128; values[index]=moving_bait;
#ifdef COLLECTION_LLVM
  limit=moving_top-16;
#else
  limit=(uintptr_t)active;
#endif
  migrations=0; memset(coro,0,sizeof coro); memset(exec,0,sizeof exec);
  coro[0]=(uintptr_t)exec; current_coro=(uintptr_t)coro;
  memset(collection_args,0,sizeof collection_args); memset(collection_kinds,0,sizeof collection_kinds);
  memset(collection_initial,0,sizeof collection_initial);
  collection_args[0]=(uintptr_t)map; collection_initial[0]=key;
  collection_kinds[1]=1;
  if(op==0) { collection_kinds[0]=1; collection_kinds[1]=0; collection_args[1]=8; collection_initial[0]=moving_bait; }
  if(op==2 || (op>=5 && op<=6) || (op>=11 && op<=14) || op==16 || op==18) collection_args[0]=(uintptr_t)set;
  if(op>=3 && op<=6) {
   collection_args[2]=(uintptr_t)&key;
   if(op==4 || op==6) { collection_args[1]=(uintptr_t)&key; collection_kinds[1]=0; collection_kinds[2]=1; }
  }
  if(op==7 || op==8) { collection_kinds[2]=2; collection_initial[1]=op==7 ? moving_bait+1 : 0; }
  if(op==10 || op==14) {
   collection_initial[0]=0; collection_initial[1]=UINT64_MAX;
   collection_kinds[2]=2;
   if(op==10) { collection_initial[2]=0; collection_kinds[3]=3; }
  }
  if(op==15 || op==16) collection_args[2]=(uintptr_t)&other;
  if(op==17 || op==18) collection_initial[0]=99;
  if(op==17) collection_kinds[2]=2;
  run_collection(targets[op]);
  bool valid=migrations==1 && !exec[ROOT_OFFSET/8];
  if(op==0) valid &= collection_result==raw_hash(moving_bait);
  if(op==1 || op==2) valid &= collection_result==raw_hash(key);
  if(op>=3 && op<=6) valid &= (collection_result&255)==1;
  if(op==7) valid &= map[4]==1 && values[index]==moving_bait+1;
  if(op==8) valid &= collection_result==1 && collection_output[1]==moving_bait;
  if(op==9) valid &= map[4]==0 && hashes[index]==UINT64_MAX;
  if(op==10 || op==14) valid &= collection_result==1 && collection_output[0]==index+1 && collection_output[1]==key;
  if(op==10) valid &= collection_output[2]==moving_bait;
  if(op==11) valid &= set[3]==1;
  if(op==12) valid &= collection_result==1;
  if(op==13) valid &= set[3]==0 && hashes[index]==UINT64_MAX;
  if(op==15 || op==16) valid &= (collection_result&255)==0;
  if(op==17) valid &= collection_result==0 && collection_output[1]==0;
  if(op==18) valid &= collection_result==0;
  if(!valid) { fprintf(stderr,"collection frame %u: wrong result after moves=%u\n",op,migrations); ++failures; }
  free(active); for(unsigned i=0;i<migrations;++i) free(retired_stacks[i]);
  active=NULL; limit=0;
 }
 return failures ? 1 : 0;
}

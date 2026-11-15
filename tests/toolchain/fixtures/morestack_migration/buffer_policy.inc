#include <stdbool.h>
uintptr_t collection_args[4],collection_kinds[4],collection_initial[4],collection_output[4],collection_result;
extern void run_collection(uintptr_t);
#ifdef BUFFER_LLVM
#define BUFFER_SYMBOL(public,source) "mehfn." #source
#else
#define BUFFER_SYMBOL(public,source) "buffer." #public
#endif
extern void buffer_move(uintptr_t,uintptr_t,int64_t) __asm__(BUFFER_SYMBOL(Move,bytesMoveRaw));
extern void buffer_portable(uintptr_t,uintptr_t,int64_t) __asm__(BUFFER_SYMBOL(Portable,bytesMovePortableRaw));
extern void buffer_copy(uintptr_t,uintptr_t,int64_t) __asm__(BUFFER_SYMBOL(Copy,bytesCopyUnalignedRaw));
extern void buffer_zero(uintptr_t,int64_t) __asm__(BUFFER_SYMBOL(Zero,bytesZeroRaw));
extern uintptr_t buffer_new(uintptr_t,int64_t) __asm__(BUFFER_SYMBOL(New,strNew));
extern uintptr_t buffer_from_c(uintptr_t) __asm__(BUFFER_SYMBOL(FromC,strFromCstring));
struct buffer_text { int32_t references; unsigned char *data; uint64_t capacity,length; };
static void *blocks[4];
static unsigned allocations,live_blocks;
uintptr_t buffer_alloc(uint64_t size) {
  if(!size || size>4096 || allocations>=4) fail("buffer allocation size/count");
  void *value=malloc(size); if(!value) fail("buffer allocation");
  memset(value,0xB6,size); blocks[allocations++]=value; ++live_blocks;
  return (uintptr_t)value;
}
static void buffer_free(void *value) {
  for(unsigned i=0;i<allocations;++i) if(blocks[i]==value) {
    blocks[i]=NULL; --live_blocks; free(value); return;
  }
  fail("buffer allocation ownership");
}
void buffer_retain(uintptr_t value) __asm__("mehfn.strRetain");
void buffer_retain(uintptr_t value) {
  struct buffer_text *text=(void *)value;
  if(text && text->references!=INT32_MAX) {
    if(text->references<=0) fail("buffer retain ownership");
    ++text->references;
  }
}
void buffer_release(uintptr_t value) __asm__("mehfn.strRelease");
void buffer_release(uintptr_t value) {
  struct buffer_text *text=(void *)value;
  if(!text || text->references==INT32_MAX) return;
  if(text->references<=0) fail("buffer release ownership");
  if(--text->references==0) {
    buffer_free((void *)*(uintptr_t *)(text->data-8)); buffer_free(text);
  }
}
int main(void) {
  const uintptr_t targets[]={(uintptr_t)buffer_move,(uintptr_t)buffer_portable,(uintptr_t)buffer_copy,
      (uintptr_t)buffer_zero,(uintptr_t)buffer_new,(uintptr_t)buffer_from_c};
  const struct { unsigned target; int destination,source,count; } cases[]={
    {0,0,16,8},{0,5,0,19},{0,0,3,17},{0,1,17,7},{0,4,4,12},{0,1,17,0},{0,1,17,-3},
    {1,3,0,21},{1,0,5,19},{1,2,18,7},{2,1,17,13},{2,0,3,17},
    {3,1,0,13},{3,0,0,8},{3,3,0,0},{3,3,0,-3},
    {4,0,3,13},{4,0,0,0},{4,0,-1,0},{5,0,8,0},{5,0,0,0},{5,0,-1,0}
  };
  unsigned failures=0;
  for(unsigned op=0;op<sizeof cases/sizeof cases[0];++op) {
    unsigned kind=cases[op].target;
    capacity=65536; active=malloc(capacity); if(!active) fail("buffer stack allocation");
    moving_top=(uintptr_t)active+capacity; moving_bait=moving_top-128; limit=moving_top-16;
    migrations=0; allocations=0; live_blocks=0; memset(blocks,0,sizeof blocks);
    memset(coro,0,sizeof coro); memset(exec,0,sizeof exec);
    coro[0]=(uintptr_t)exec; current_coro=(uintptr_t)coro;
    memset(collection_args,0,sizeof collection_args); memset(collection_kinds,0,sizeof collection_kinds);
    unsigned char *initial=(void *)collection_initial,expected[32];
    for(unsigned i=0;i<32;++i) initial[i]=(unsigned char)(i+1);
    memcpy(initial,&moving_bait,8); initial[20]=0; initial[31]=0; memcpy(expected,initial,32);
    const unsigned char *text=cases[op].source<0 ? NULL : initial+cases[op].source;
    size_t length=kind==5 ? (text ? strlen((const char *)text) : 0) : (size_t)cases[op].count;
    if(kind<3) {
      collection_kinds[0]=cases[op].destination+1; collection_kinds[1]=cases[op].source+1;
      collection_args[2]=(uint64_t)(int64_t)cases[op].count;
      if(cases[op].count>0) memmove(expected+cases[op].destination,text,length);
    } else if(kind==3) {
      collection_kinds[0]=cases[op].destination+1; collection_args[1]=(uint64_t)(int64_t)cases[op].count;
      if(cases[op].count>0) memset(expected+cases[op].destination,0,length);
    } else {
      if(text) collection_kinds[0]=cases[op].source+1;
      collection_args[1]=length;
    }
    run_collection(targets[kind]);
    bool valid=migrations==(kind>=4 ? 3u : 1u) && !exec[ROOT_OFFSET/8];
    if(kind<4) valid &= !memcmp(collection_output,expected,32) && !allocations && !live_blocks;
    else {
      struct buffer_text *result=(void *)collection_result;
      valid &= result && result->references==1 && result->length==length && result->capacity>=length+1 &&
          !result->data[length] && (!length || !memcmp(result->data,text,length)) && allocations==2;
      buffer_release(collection_result); valid &= !live_blocks;
    }
    if(!valid) { fprintf(stderr,"buffer entry %u: wrong result after moves=%u\n",op,migrations); ++failures; }
    free(active); for(unsigned i=0;i<migrations;++i) free(retired_stacks[i]);
    active=NULL; limit=0;
  }
  return failures ? 1 : 0;
}

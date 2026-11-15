#include <stdbool.h>
uintptr_t collection_args[4],collection_kinds[4],collection_initial[4],collection_output[4],collection_result;
extern void run_collection(uintptr_t);
#ifndef RAW_OPERAND_PREFIX
#define RAW_OPERAND_PREFIX "rawOperands."
#endif
extern uint64_t raw_load(uintptr_t,uint64_t) __asm__(RAW_OPERAND_PREFIX "Load");
extern void raw_store(uintptr_t,uint64_t) __asm__(RAW_OPERAND_PREFIX "Store");
extern uint64_t typed_load(uintptr_t,uint64_t) __asm__(RAW_OPERAND_PREFIX "TypedLoad");
extern void typed_store(uintptr_t,uint64_t) __asm__(RAW_OPERAND_PREFIX "TypedStore");
extern uint64_t atomic_add(uintptr_t,uint64_t) __asm__(RAW_OPERAND_PREFIX "AtomicAdd");
int main(void) {
  const uintptr_t targets[]={(uintptr_t)raw_load,(uintptr_t)raw_store,(uintptr_t)typed_load,(uintptr_t)typed_store,(uintptr_t)atomic_add};
  unsigned failures=0;
  for(unsigned op=0;op<sizeof targets/sizeof targets[0];++op) {
    capacity=65536; active=malloc(capacity); if(!active) fail("stack allocation");
    moving_top=(uintptr_t)active+capacity; moving_bait=moving_top-128;
    limit=(uintptr_t)active; migrations=0;
    memset(coro,0,sizeof coro); memset(exec,0,sizeof exec);
    coro[0]=(uintptr_t)exec; current_coro=(uintptr_t)coro;
    memset(collection_args,0,sizeof collection_args); memset(collection_kinds,0,sizeof collection_kinds);
    memset(collection_initial,0,sizeof collection_initial);
    collection_kinds[0]=1; collection_args[1]=moving_bait; collection_initial[0]=17;
    run_collection(targets[op]);
    bool valid=migrations==1 && !exec[ROOT_OFFSET/8];
    if(op==0 || op==2) valid &= collection_result==17;
    else if(op==4) valid &= collection_result==17+moving_bait && collection_output[0]==17+moving_bait;
    else valid &= collection_output[0]==moving_bait;
    if(!valid) { fprintf(stderr,"raw operand %u: wrong result after moves=%u\n",op,migrations); ++failures; }
    free(active); for(unsigned i=0;i<migrations;++i) free(retired_stacks[i]);
    active=NULL; limit=0;
  }
  return failures ? 1 : 0;
}

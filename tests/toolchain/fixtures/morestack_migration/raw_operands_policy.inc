#include <stdbool.h>
uintptr_t collection_args[4],collection_kinds[4],collection_initial[4],collection_output[4],collection_result;
extern void run_collection(uintptr_t);
#ifndef RAW_OPERAND_PREFIX
#define RAW_OPERAND_PREFIX "rawOperands."
#endif
#ifndef RAW_OPERAND_POINTER_ALIASES
#define RAW_OPERAND_POINTER_ALIASES 1
#endif
extern uint64_t raw_load(uintptr_t,uint64_t) __asm__(RAW_OPERAND_PREFIX "Load");
extern void raw_store(uintptr_t,uint64_t) __asm__(RAW_OPERAND_PREFIX "Store");
extern uint64_t typed_load(uintptr_t,uint64_t) __asm__(RAW_OPERAND_PREFIX "TypedLoad");
extern void typed_store(uintptr_t,uint64_t) __asm__(RAW_OPERAND_PREFIX "TypedStore");
extern uint64_t atomic_add(uintptr_t,uint64_t) __asm__(RAW_OPERAND_PREFIX "AtomicAdd");
extern uintptr_t reference_load(uintptr_t,uint64_t) __asm__(RAW_OPERAND_PREFIX "ReferenceLoad");
extern void reference_store(uintptr_t,uint64_t) __asm__(RAW_OPERAND_PREFIX "ReferenceStore");
extern uint64_t pointer_alias(uintptr_t,uint64_t) __asm__(RAW_OPERAND_PREFIX "PointerAlias");
extern uint64_t mixed_alias(uintptr_t,uint64_t) __asm__(RAW_OPERAND_PREFIX "MixedAlias");
extern uint64_t scalar_alias(uintptr_t,uint64_t) __asm__(RAW_OPERAND_PREFIX "ScalarAlias");
extern uint64_t pointer_difference(uintptr_t,uint64_t) __asm__(RAW_OPERAND_PREFIX "PointerDifference");
extern uint64_t compound_alias(uintptr_t,uint64_t) __asm__(RAW_OPERAND_PREFIX "CompoundAlias");
extern uint64_t expression_alias(uintptr_t,uint64_t) __asm__(RAW_OPERAND_PREFIX "ExpressionAlias");
extern uint64_t mixed_expression(uintptr_t,uint64_t) __asm__(RAW_OPERAND_PREFIX "MixedExpression");
extern uint64_t foreign_argument(uintptr_t,uint64_t) __asm__(RAW_OPERAND_PREFIX "ForeignArgument");
extern uint64_t foreign_stack_argument(uintptr_t,uint64_t) __asm__(RAW_OPERAND_PREFIX "ForeignStackArgument");
extern uint64_t direct_expression(uintptr_t,uint64_t) __asm__(RAW_OPERAND_PREFIX "DirectExpression");
extern uint64_t inline_argument(uintptr_t,uint64_t) __asm__(RAW_OPERAND_PREFIX "InlineArgument");
extern uint64_t compound_expression(uintptr_t,uint64_t) __asm__(RAW_OPERAND_PREFIX "CompoundExpression");
extern uint64_t pointer_argument(uintptr_t,uint64_t) __asm__(RAW_OPERAND_PREFIX "PointerArgument");
extern uint64_t pointer_result(uintptr_t,uint64_t) __asm__(RAW_OPERAND_PREFIX "PointerResult");
extern uint64_t scalar_argument(uintptr_t,uint64_t) __asm__(RAW_OPERAND_PREFIX "ScalarArgument");
extern uint64_t pointer_forward(uintptr_t,uint64_t) __asm__(RAW_OPERAND_PREFIX "PointerForward");
extern uint64_t scalar_forward(uintptr_t,uint64_t) __asm__(RAW_OPERAND_PREFIX "ScalarForward");
extern uint64_t mixed_result(uintptr_t,uint64_t) __asm__(RAW_OPERAND_PREFIX "MixedResult");
extern uint64_t stack_argument(uintptr_t,uint64_t) __asm__(RAW_OPERAND_PREFIX "StackArgument");
extern uint64_t pointer_chain(uintptr_t,uint64_t) __asm__(RAW_OPERAND_PREFIX "PointerChain");
extern uint64_t deferred_result(uintptr_t,uint64_t) __asm__(RAW_OPERAND_PREFIX "DeferredResult");
extern uint64_t public_forward(uintptr_t,uint64_t) __asm__(RAW_OPERAND_PREFIX "ForwardValue");
extern uint64_t no_argument_result(uintptr_t,uint64_t) __asm__(RAW_OPERAND_PREFIX "NoArgumentResult");
extern uint64_t borrow_cleanup_result(uintptr_t,uint64_t) __asm__(RAW_OPERAND_PREFIX "BorrowCleanupResult");
extern uint64_t owned_cleanup_result(uintptr_t,uint64_t) __asm__(RAW_OPERAND_PREFIX "OwnedCleanupResult");
extern uint64_t tuple_direct(uintptr_t,uint64_t) __asm__(RAW_OPERAND_PREFIX "TupleDirect");
extern uint64_t tuple_grouped(uintptr_t,uint64_t) __asm__(RAW_OPERAND_PREFIX "TupleGrouped");
extern uint64_t tuple_forward(uintptr_t,uint64_t) __asm__(RAW_OPERAND_PREFIX "TupleForward");
extern uint64_t tuple_parameter(uintptr_t,uint64_t) __asm__(RAW_OPERAND_PREFIX "TupleParameter");
extern uint64_t tuple_mixed(uintptr_t,uint64_t) __asm__(RAW_OPERAND_PREFIX "TupleMixed");
extern uint64_t tuple_deferred(uintptr_t,uint64_t) __asm__(RAW_OPERAND_PREFIX "TupleDeferred");
extern uint64_t tuple_evaluation(uintptr_t,uint64_t) __asm__(RAW_OPERAND_PREFIX "TupleEvaluation");
extern uint64_t tuple_borrow_cleanup(uintptr_t,uint64_t) __asm__(RAW_OPERAND_PREFIX "TupleBorrowCleanup");
extern uint64_t tuple_owned_cleanup(uintptr_t,uint64_t) __asm__(RAW_OPERAND_PREFIX "TupleOwnedCleanup");
extern uint64_t numeric_tuple_cleanup(uintptr_t,uint64_t) __asm__(RAW_OPERAND_PREFIX "NumericTupleCleanup");
extern uint64_t tuple_later_lane(uintptr_t,uint64_t) __asm__(RAW_OPERAND_PREFIX "TupleLaterLane");
extern uint64_t parallel_evaluation(uintptr_t,uint64_t) __asm__(RAW_OPERAND_PREFIX "ParallelEvaluation");
extern uint64_t parallel_scalar_overwrite(uintptr_t,uint64_t) __asm__(RAW_OPERAND_PREFIX "ParallelScalarOverwrite");
extern uint64_t tuple_scalar_overwrite(uintptr_t,uint64_t) __asm__(RAW_OPERAND_PREFIX "TupleScalarOverwrite");
#if RAW_OPERAND_POINTER_ALIASES
struct raw_pair { uintptr_t pointer; uint64_t bits; };
extern struct raw_pair public_tuple(uintptr_t,uint64_t) __asm__(RAW_OPERAND_PREFIX "DeferredPair");
static uint64_t c_tuple_control(uintptr_t address,uint64_t bait) {
  struct raw_pair result=public_tuple(address,bait);
  if(result.pointer!=moving_top-24 || result.bits!=bait) return 0;
  uint64_t value; memcpy(&value,(const void *)result.pointer,8);
  return value;
}
#endif
uintptr_t pointerSource(void) { return moving_top-32; }
int64_t readRaw(uintptr_t address,uintptr_t offset) {
  int64_t value; memcpy(&value,(const void *)(address+offset),sizeof value); return value;
}
int64_t readRawStack(uint64_t a,uint64_t b,uint64_t c,uint64_t d,uint64_t e,uint64_t f,uintptr_t address,uintptr_t offset) {
  if(a!=1 || b!=2 || c!=3 || d!=4 || e!=5 || f!=6) fail("raw stack argument ABI");
  return readRaw(address,offset);
}
struct raw_text { int32_t references; const char *data; uint64_t capacity,length; };
static struct raw_text input={1,"raw",0,3};
static uintptr_t literal;
uintptr_t raw_owner_moves;
static unsigned bad_owner,owner_calls,frame_allocations;
static int immortal_text(uintptr_t value) {
  // Missing roots read the retired stack's poison word. Keep that control
  // semantic, without dereferencing its deliberately invalid pointer.
  if(!value || value==UINT64_C(0x5A5A5A5A5A5A5A5A)) return 0;
  const struct raw_text *text=(const void *)value;
  return text->references==INT32_MAX &&
      (!text->length || (text->length==3 && !memcmp(text->data,"raw",3)));
}
uintptr_t raw_alloc(uintptr_t size) __asm__("mehfn.runtimeRawAlloc");
uintptr_t raw_alloc(uintptr_t size) {
  if(size!=32) fail("unexpected frame allocation size");
  void *value=malloc(size); if(!value) fail("frame allocation");
  ++frame_allocations; return (uintptr_t)value;
}
void raw_free(uintptr_t value) __asm__("mehfn.runtimeRawFree");
void raw_free(uintptr_t value) {
  if(!value || !frame_allocations) fail("frame allocation ownership");
  --frame_allocations; free((void *)value);
}
void raw_retain_check(uintptr_t value) {
  ++owner_calls;
  if(value==(uintptr_t)&input) ++input.references;
  else if(!immortal_text(value)) ++bad_owner;
  else if(((const struct raw_text *)value)->length) literal=value;
}
void raw_release_check(uintptr_t value) {
  ++owner_calls;
  if(value==(uintptr_t)&input) {
    if(input.references<=0) ++bad_owner; else --input.references;
  } else if(value && !immortal_text(value)) ++bad_owner;
}
int main(void) {
  const uintptr_t targets[]={
    (uintptr_t)raw_load,(uintptr_t)raw_store,(uintptr_t)typed_load,
    (uintptr_t)typed_store,(uintptr_t)atomic_add,(uintptr_t)reference_load,
    (uintptr_t)reference_store,
#if RAW_OPERAND_POINTER_ALIASES
    (uintptr_t)pointer_alias,(uintptr_t)mixed_alias,(uintptr_t)mixed_alias,
    (uintptr_t)scalar_alias,(uintptr_t)pointer_difference,(uintptr_t)compound_alias,
    (uintptr_t)expression_alias,(uintptr_t)mixed_expression,(uintptr_t)mixed_expression,
    (uintptr_t)foreign_argument,(uintptr_t)foreign_stack_argument,
    (uintptr_t)direct_expression,(uintptr_t)inline_argument,(uintptr_t)compound_expression,
    (uintptr_t)pointer_argument,(uintptr_t)pointer_result,(uintptr_t)scalar_argument,
    (uintptr_t)pointer_forward,(uintptr_t)scalar_forward,(uintptr_t)mixed_result,
    (uintptr_t)mixed_result,(uintptr_t)stack_argument,(uintptr_t)pointer_chain,
    (uintptr_t)deferred_result,(uintptr_t)public_forward,(uintptr_t)no_argument_result,
    (uintptr_t)borrow_cleanup_result,(uintptr_t)owned_cleanup_result,
    (uintptr_t)tuple_direct,(uintptr_t)tuple_grouped,(uintptr_t)tuple_forward,
    (uintptr_t)tuple_parameter,(uintptr_t)tuple_mixed,(uintptr_t)tuple_mixed,
    (uintptr_t)tuple_deferred,(uintptr_t)tuple_evaluation,
    (uintptr_t)tuple_borrow_cleanup,(uintptr_t)tuple_owned_cleanup,(uintptr_t)c_tuple_control,
    (uintptr_t)numeric_tuple_cleanup,(uintptr_t)tuple_later_lane,(uintptr_t)parallel_evaluation,
    (uintptr_t)parallel_scalar_overwrite,(uintptr_t)tuple_scalar_overwrite,
#endif
  };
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
    input.references=1; literal=0; bad_owner=0; owner_calls=0; raw_owner_moves=op==5 || op==6 || op==33 || op==34 || op==43 || op==44 || op==46;
    if(op==5 || op==6) collection_initial[0]=(uintptr_t)&input;
    if(op>=7) {
      collection_initial[0]=moving_top-24;
      collection_initial[1]=11;
      collection_initial[2]=17;
    }
    if(op==8 || op==9 || op==14 || op==15) {
      collection_args[1]=op==8 || op==14;
      collection_initial[0]=moving_top-16;
      collection_initial[1]=moving_bait;
    }
    if(op==10 || op==11) collection_initial[0]=moving_bait;
    if(op==11) collection_initial[1]=0;
    if(op==23 || op==25 || op==27 || op==31 || op==40) collection_initial[0]=moving_bait;
    if(op==27 || op==40) collection_args[1]=0;
    if(op==31) { collection_kinds[0]=0; collection_args[0]=moving_bait; }
    run_collection(targets[op]);
    raw_owner_moves=0;
    bool valid=migrations==1+owner_calls+(op==24 || op==25 || op==29) && !exec[ROOT_OFFSET/8] && !frame_allocations &&
        !coro[(CORO_SIZE-8)/8];
    if(op==0 || op==2) valid &= collection_result==17;
    else if(op==4) valid &= collection_result==17+moving_bait && collection_output[0]==17+moving_bait;
    else if(op<5) valid &= collection_output[0]==moving_bait;
    else if(op==5) {
      valid &= collection_result==(uintptr_t)&input && input.references==2;
      if(collection_result==(uintptr_t)&input) raw_release_check(collection_result);
      valid &= input.references==1;
      raw_release_check((uintptr_t)&input);
      valid &= input.references==0;
    } else if(op==6) {
      valid &= input.references==0 && literal && collection_output[0]==literal;
      if(literal && collection_output[0]==literal) {
        const struct raw_text *text=(const void *)literal;
        valid &= text->references==INT32_MAX && text->length==3 && !memcmp(text->data,"raw",3);
      }
    } else if(op==9 || op==10 || op==11 || op==15 || op==23 || op==25 || op==27 || op==31 || op==40 || op==46 || op==49 || op==50) valid &= collection_result==moving_bait;
    else if(op==16 || op==17 || op==19 || op>=21) valid &= collection_result==11;
    else valid &= collection_result==17;
    valid &= !bad_owner;
    if(!valid) { fprintf(stderr,"raw operand %u: wrong result after moves=%u\n",op,migrations); ++failures; }
    free(active); for(unsigned i=0;i<migrations;++i) free(retired_stacks[i]);
    active=NULL; limit=0;
  }
  return failures ? 1 : 0;
}

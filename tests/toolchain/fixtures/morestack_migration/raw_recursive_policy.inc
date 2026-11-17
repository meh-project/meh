uintptr_t collection_args[4],collection_kinds[4],collection_initial[4],collection_output[4],collection_result;
extern void run_collection(uintptr_t);
#ifndef RAW_RECURSIVE_PREFIX
#define RAW_RECURSIVE_PREFIX "rawRecursive."
#endif
extern uint64_t raw_direct(uintptr_t,uint64_t,int64_t) __asm__(RAW_RECURSIVE_PREFIX "RawDirect");
extern uint64_t raw_result(uintptr_t,uint64_t,int64_t) __asm__(RAW_RECURSIVE_PREFIX "RawResult");
extern uint64_t raw_numeric(uintptr_t,uint64_t,int64_t) __asm__(RAW_RECURSIVE_PREFIX "RawNumeric");
extern uint64_t raw_mutual(uintptr_t,uint64_t,int64_t) __asm__(RAW_RECURSIVE_PREFIX "RawMutual");
extern uint64_t raw_stack(uintptr_t,uint64_t,int64_t) __asm__(RAW_RECURSIVE_PREFIX "RawStack");
extern uint64_t raw_float(uintptr_t,uint64_t,int64_t) __asm__(RAW_RECURSIVE_PREFIX "RawFloat");
extern uint64_t raw_alias(uintptr_t,uint64_t,int64_t) __asm__(RAW_RECURSIVE_PREFIX "RawAlias");
#ifdef RAW_CALLBACK_CONTROL
#include <signal.h>
extern uint64_t raw_callbacks(uintptr_t,uint64_t,int64_t) __asm__(RAW_RECURSIVE_PREFIX "RawCallbacks");
extern void raw_callback_read(uintptr_t) __asm__(RAW_RECURSIVE_PREFIX "CallbackRead");
extern uintptr_t raw_callback_address(void) __asm__(RAW_RECURSIVE_PREFIX "CallbackAddress");
extern uint64_t raw_callback_result(void) __asm__(RAW_RECURSIVE_PREFIX "CallbackResult");
extern void raw_invoke(uintptr_t,uintptr_t) __asm__(RAW_RECURSIVE_PREFIX "RawInvoke");
static void raw_foreign(uintptr_t address) { ++*(uint64_t *)address; }
#endif
#ifdef RAW_FRAME_ADDRESS_CONTROL
extern uint64_t raw_frame(uintptr_t,uint64_t,int64_t) __asm__(RAW_RECURSIVE_PREFIX "RawFrame");
extern uint64_t raw_context_frame(uintptr_t,uint64_t,int64_t) __asm__(RAW_RECURSIVE_PREFIX "RawContextFrame");
extern uint64_t raw_signal_sp(uintptr_t,uint64_t,int64_t) __asm__(RAW_RECURSIVE_PREFIX "RawSignalSP");
extern uint64_t raw_signal_fp(uintptr_t,uint64_t,int64_t) __asm__(RAW_RECURSIVE_PREFIX "RawSignalFP");
#endif
#ifdef RAW_NUMERIC_TUPLE_CONTROL
extern uint64_t raw_tuple(uintptr_t,uint64_t,int64_t) __asm__(RAW_RECURSIVE_PREFIX "RawNumericTuple");
#endif
static uint64_t raw_expected(unsigned op,int64_t n,uint64_t bait) {
	#ifdef RAW_CALLBACK_CONTROL
	if(op==8) return 11*(uint64_t)(n+1);
	#endif
	if(op==0 || op==3 || op==4) return 11*(uint64_t)(n+1);
#ifdef RAW_FRAME_ADDRESS_CONTROL
	if(op>=7 && op<=10) return 11*(uint64_t)(n+1);
	if(op==11) return 8;
#else
	if(op==7) return 8;
#endif
	if(op==2 || op==6) return bait;
	if(op==5) return 11+(uint64_t)n;
	return 11;
}
int main(void) {
#ifdef RAW_CALLBACK_CONTROL
	uint64_t word=11;
	if(raw_callback_address()!=(uintptr_t)raw_callback_read) fail("raw callback public symbol identity");
	raw_callback_read((uintptr_t)&word);
	if(raw_callback_result()!=11) fail("raw callback direct C ABI");
	raw_invoke((uintptr_t)raw_foreign,(uintptr_t)&word);
	if(word!=12) fail("raw callback C callee ABI");
#ifndef LLVM_CONTROL
	pid_t child=fork(); if(child<0) fail("raw callback contract fork");
	if(!child) { limit=1; raw_invoke((uintptr_t)raw_foreign,(uintptr_t)&word); _exit(99); }
	int status=0;
	if(waitpid(child,&status,0)!=child || !WIFSIGNALED(status) || WTERMSIG(status)!=SIGILL)
		fail("untagged raw movable-stack callback was not rejected");
#endif
#endif
	uint64_t (*const targets[])(uintptr_t,uint64_t,int64_t)={raw_direct,raw_result,raw_numeric,
		raw_mutual,raw_stack,raw_float,raw_alias
#ifdef RAW_FRAME_ADDRESS_CONTROL
		,raw_frame,raw_context_frame,raw_signal_sp,raw_signal_fp
#endif
#ifdef RAW_NUMERIC_TUPLE_CONTROL
		,raw_tuple
#endif
#ifdef RAW_CALLBACK_CONTROL
		,raw_callbacks
#endif
	};
	const int64_t depths[]={0,1,40,160};
	unsigned failures=0;
	for(unsigned op=0;op<sizeof targets/sizeof targets[0];++op) {
		for(unsigned index=0;index<sizeof depths/sizeof depths[0];++index) {
			int64_t n=depths[index];
#ifdef RAW_RECURSIVE_HOST_CONTROL
			uint64_t bait=UINT64_C(0x8123456789abcdef);
			uintptr_t values[4]={0,11,bait,0}; values[0]=(uintptr_t)&values[1];
			if(targets[op]((uintptr_t)values,bait,n)!=raw_expected(op,n,bait)) {
				fprintf(stderr,"raw recursion C ABI %u depth=%lld: wrong result\n",op,(long long)n);
				++failures;
			}
#else
			capacity=65536; active=malloc(capacity); if(!active) fail("stack allocation");
			moving_top=(uintptr_t)active+capacity; moving_bait=moving_top-128;
			// The public address is consumed before the first recursive check.
			// Private pointer parameters must be registered before later growth.
			limit=moving_top-2048; migrations=0;
			memset(coro,0,sizeof coro); memset(exec,0,sizeof exec);
			coro[0]=(uintptr_t)exec; current_coro=(uintptr_t)coro;
			memset(collection_args,0,sizeof collection_args); memset(collection_kinds,0,sizeof collection_kinds);
			memset(collection_initial,0,sizeof collection_initial);
			collection_kinds[0]=1; collection_args[1]=moving_bait; collection_args[2]=(uint64_t)n;
			collection_initial[0]=moving_top-24; collection_initial[1]=11;
			collection_initial[2]=moving_bait;
			run_collection((uintptr_t)targets[op]);
			uint64_t expected=raw_expected(op,n,moving_bait);
			if(collection_result!=expected || (n==160 && migrations<2) || exec[ROOT_OFFSET/8] || coro[(CORO_SIZE-8)/8]) {
				fprintf(stderr,"raw recursion %u depth=%lld: wrong result after moves=%u\n",op,(long long)n,migrations);
				++failures;
			}
			free(active); for(unsigned i=0;i<migrations;++i) free(retired_stacks[i]);
			active=NULL; limit=0; current_coro=0;
#endif
		}
	}
	return failures ? 1 : 0;
}

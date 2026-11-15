#include <stdbool.h>
#include <stdint.h>
#include <stdlib.h>

/* Ordinary C stacks do not migrate. Keep an unexpected growth call fatal. */
uintptr_t meh_stack_limit(void) { return 0; }
void meh_morestack(void) { abort(); }
static unsigned root_pushes,root_pops;
void root_push(uintptr_t block) __asm__("rootPushProbe");
void root_push(uintptr_t block) {
	const uintptr_t *record=(const uintptr_t *)block;
#ifdef NATIVE_ROOTS
	if(record[1]!=2) abort();
#else
	if(!record[1] || record[1]>16) abort();
#endif
	for(uintptr_t i=0;i<record[1];++i) if(record[3+2*i]!=8) abort();
	++root_pushes;
}
void root_pop(void) __asm__("rootPopProbe");
void root_pop(void) { ++root_pops; }
uintptr_t allocateRaw(uint64_t size) { return (uintptr_t)calloc(1,(size_t)size); }
extern uintptr_t raw_allocation(void) __asm__("mehfn.rawAllocationProbe");

extern int64_t state __asm__("var.runtimeRootState");
extern int64_t lower(int64_t) __asm__("mehfn.lowerValue");
extern int64_t unused(void) __asm__("mehfn.unreferencedValue");
extern int8_t signed_result(void) __asm__("mehfn.signedResult");
extern uint8_t unsigned_result(void) __asm__("mehfn.unsignedResult");
extern bool invert(bool) __asm__("mehfn.invert");
extern int64_t builtin_year(int64_t) __asm__("mehfn.builtinYearProbe");
extern int64_t held __asm__("var.mapHeld");
extern int64_t dropped __asm__("var.mapDropped");
extern int64_t builtin_map(uintptr_t,int64_t) __asm__("mehfn.builtinMapRead");
extern int64_t joined __asm__("var.taskJoined");
extern int64_t cancelled __asm__("var.taskCancelled");
extern int64_t task_timeout __asm__("var.taskTimeout");
extern int64_t task_order __asm__("var.taskOrder");
extern void task_wait(int64_t) __asm__("mehfn.builtinTaskWait");
extern void task_cancel(int64_t) __asm__("mehfn.builtinTaskCancel");
extern bool task_wait_timeout(int64_t,int64_t) __asm__("mehfn.builtinTaskWaitTimeout");
extern bool task_cancel_timeout(int64_t,int64_t) __asm__("mehfn.builtinTaskCancelTimeout");
extern bool task_ordered(void) __asm__("mehfn.builtinTaskOrder");
struct pair { int64_t value; bool negative; };
extern struct pair pair(int64_t) __asm__("mehfn.pair");
int main(void) {
	if(state!=17 || lower(2)!=19 || unused()!=51) return 1;
	state=-5; if(lower(7)!=2) return 2;
	if(signed_result()!=-7 || unsigned_result()!=255 || !invert(false) || invert(true)) return 3;
	struct pair a=pair(-9),b=pair(8);
	if(a.value!=-8 || !a.negative || b.value!=9 || b.negative) return 4;
	uintptr_t p=raw_allocation();
	if(!p || *(uint64_t *)p!=0x1234) return 5;
	free((void *)p);
	if(builtin_year(-7)!=1993 || builtin_year(13)!=2013) return 6;
	task_wait(-9); task_cancel(13);
	if(joined!=-9 || cancelled!=13) return 7;
	if(!task_wait_timeout(5,7) || joined!=5 || task_timeout!=7) return 8;
	if(task_wait_timeout(9,0) || joined!=9 || task_timeout!=0) return 9;
	if(!task_cancel_timeout(-3,0) || cancelled!=-3 || joined!=-3 || task_timeout!=0) return 10;
	if(task_cancel_timeout(9,0) || cancelled!=9 || joined!=9 || task_timeout!=0) return 11;
	if(!task_ordered() || task_order!=12 || joined!=-7 || task_timeout!=8) return 12;
	if(builtin_map(256,7)!=263 || held!=dropped || root_pushes!=root_pops) return 13;
#ifdef NATIVE_ROOTS
	/* The bounded entry still probes roots; the raw body sees the zero limit. */
	if(!held || root_pushes!=1) return 14;
#endif
	return 0;
}

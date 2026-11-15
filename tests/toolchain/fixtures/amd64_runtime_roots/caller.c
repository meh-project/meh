#include <stdbool.h>
#include <stdint.h>
#include <stdlib.h>

/* Ordinary C stacks do not migrate. Keep an unexpected growth call fatal. */
uintptr_t meh_stack_limit(void) { return 0; }
void meh_morestack(void) { abort(); }
uintptr_t allocateRaw(uint64_t size) { return (uintptr_t)calloc(1,(size_t)size); }
extern uintptr_t raw_allocation(void) __asm__("mehfn.rawAllocationProbe");

extern int64_t state __asm__("var.runtimeRootState");
extern int64_t lower(int64_t) __asm__("mehfn.lowerValue");
extern int64_t unused(void) __asm__("mehfn.unreferencedValue");
extern int8_t signed_result(void) __asm__("mehfn.signedResult");
extern uint8_t unsigned_result(void) __asm__("mehfn.unsignedResult");
extern bool invert(bool) __asm__("mehfn.invert");
extern int64_t builtin_year(int64_t) __asm__("mehfn.builtinYearProbe");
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
	return 0;
}

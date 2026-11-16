#include <assert.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdlib.h>

extern bool diagnostic(void) __asm__("mehfn.diagnosticValue");
extern bool tracking(void) __asm__("mehfn.trackingValue");
extern bool global_value(void) __asm__("mehfn.globalValue");
extern int64_t workers(void) __asm__("mehfn.workerValue");
extern bool race(void) __asm__("mehfn.raceValue");
extern bool user(void) __asm__("mehfn.userValue");
extern bool shadow(bool) __asm__("mehfn.parameterShadow");
extern void early(void) __asm__("mehfn.earlyGuard");
extern int64_t branch(void) __asm__("mehfn.branchValue");
extern bool disabled(void) __asm__("mehfn.disabledCalls");
extern int64_t effects(bool) __asm__("mehfn.effects");
bool unavailablePolicyCall(void) { abort(); }
/* These controls run on a stationary C stack. Growth is an unexpected call. */
uintptr_t meh_stack_limit(void) { return 0; }
void meh_morestack(void) { abort(); }

int main(void)
{
	assert(diagnostic()==EXPECTED_DIAGNOSTICS);
	assert(tracking()==EXPECTED_DIAGNOSTICS);
#if EXPECTED_DIAGNOSTICS
	assert(global_value() && user());
#endif
	assert(workers()==EXPECTED_WORKERS);
	assert(!race() && !shadow(false) && shadow(true));
	early();
	assert(branch()==(EXPECTED_DIAGNOSTICS ? 11 : 7));
	assert(disabled());
#if EXPECTED_DIAGNOSTICS
	assert(effects(false)==12 && effects(true)==12);
#endif
	return 0;
}

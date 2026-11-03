#include <stdint.h>
#include <stdio.h>
#include <unwind.h>

struct probe_range { void (*call)(void); const void *end; };
extern const struct probe_range unwind_ranges[3];
static const struct probe_range *current;
static int saw_probe;
static int saw_caller;
static int failed;

static _Unwind_Reason_Code visit(struct _Unwind_Context *context, void *argument)
{
	(void)argument;
	uintptr_t pc = _Unwind_GetIP(context);
	if (pc >= (uintptr_t)current->call && pc < (uintptr_t)current->end) {
		saw_probe = 1;
	} else if (saw_probe) {
		saw_caller = 1;
		return _URC_END_OF_STACK;
	}
	return _URC_NO_REASON;
}

__attribute__((noinline)) void unwind_callee(void)
{
	_Unwind_Backtrace(visit, NULL);
	if (!saw_probe || !saw_caller) failed = 1;
}

int main(void)
{
	for (int index = 0; index < 3; index++) {
		current = &unwind_ranges[index];
		saw_probe = 0;
		saw_caller = 0;
		current->call();
		if (failed) {
			fprintf(stderr, "Unwind failed to cross generated frame %d\n", index);
			return 1;
		}
	}
	return 0;
}

#include <stdint.h>
/* These C controls register no weak slots. Class controls use the nonempty
 * registry in class-runtime.c to verify invalidation before every class free. */
void weak_nil(uintptr_t address) __asm__("mehfn.weakNil");
void weak_nil(uintptr_t address) { (void)address; }

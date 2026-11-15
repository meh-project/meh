#include <stdint.h>

// These hosted C fixtures have no coroutine descriptor and never migrate.
// Production coroRootsPush/Pop return immediately when meh_tls_coro_get is zero.
// Moving-stack controls link the production root helpers separately.
uintptr_t fixtureStackLimit(void) __asm__("meh_stack_limit");
uintptr_t fixtureStackLimit(void) { return 0; }
void fixtureRootsPush(uint64_t block) __asm__("mehfn.coroRootsPush");
void fixtureRootsPush(uint64_t block) { (void)block; }
void fixtureRootsPop(void) __asm__("mehfn.coroRootsPop");
void fixtureRootsPop(void) {}

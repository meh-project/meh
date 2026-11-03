#include <stdint.h>

extern uintptr_t string_from_c(uintptr_t) __asm__("_mehfn.strFromCstring");
extern void environment_set(uintptr_t, uintptr_t) __asm__("_mehfn.runtimeEnvSet");

/* Seed state in the owning image before the executable initialises its own
 * globals. Importers must preserve both the list and its owned string. */
__attribute__((constructor))
static void seed_environment(void)
{
	__asm__ volatile("mov x28, xzr" ::: "x28");
	environment_set(string_from_c((uintptr_t)"MEH_NATIVE_SEEDED"),
		string_from_c((uintptr_t)"preserved"));
}

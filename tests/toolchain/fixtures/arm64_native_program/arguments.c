#include <stdint.h>
#include <string.h>
#include <dlfcn.h>

int64_t native_args_probe(void)
{
	int64_t *count = dlsym(RTLD_DEFAULT, "var.runtimeArgc");
	char ***arguments = dlsym(RTLD_DEFAULT, "var.runtimeArgv");
	char ***environment = dlsym(RTLD_DEFAULT, "var.runtimeEnvp");
	if (!count || !arguments || !environment || *count != 2 || strcmp((*arguments)[1], "argument")) return 31;
	for (char **entry = *environment; entry && *entry; entry++) {
		if (!strcmp(*entry, "MEH_NATIVE_STARTUP_CHECK=present")) return 7;
	}
	return 32;
}

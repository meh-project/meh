void *GetModuleHandleA(const char *);
void *LoadLibraryExA(const char *, void *, unsigned);
void *FindResourceA(void *, const char *, const char *);
unsigned SizeofResource(void *, void *);
void *LoadResource(void *, void *);
void *LockResource(void *);
int FreeLibrary(void *);

static int matches(void *module)
{
	const char expected[] = "resource bytes";
	if (!module) return 0;
	void *resource = FindResourceA(module, (const char *)73, (const char *)10);
	if (!resource || SizeofResource(module, resource) != sizeof(expected) - 1) return 0;
	void *handle = LoadResource(module, resource);
	if (!handle) return 0;
	const char *data = LockResource(handle);
	if (!data) return 0;
	for (unsigned i = 0; i < sizeof(expected) - 1; ++i)
		if (data[i] != expected[i]) return 0;
	return 1;
}

int read_resources(void)
{
	if (!matches(GetModuleHandleA(0))) return 1;
	void *dll = LoadLibraryExA(".\\resources.dll", 0, 2);
	if (!matches(dll)) return 2;
	if (!FreeLibrary(dll)) return 3;
	return 73;
}

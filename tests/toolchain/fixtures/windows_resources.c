void *GetModuleHandleA(const char *);
void *LoadLibraryExA(const char *, void *, unsigned);
void *FindResourceA(void *, const char *, const char *);
void *FindResourceExA(void *, const char *, const char *, unsigned short);
unsigned SizeofResource(void *, void *);
void *LoadResource(void *, void *);
void *LockResource(void *);
int FreeLibrary(void *);

static int matches(void *module, void *resource, const char *expected, unsigned length)
{
	if (!resource || SizeofResource(module, resource) != length) return 0;
	void *handle = LoadResource(module, resource);
	if (!handle) return 0;
	const char *data = LockResource(handle);
	if (!data) return 0;
	for (unsigned i = 0; i < length; ++i)
		if (data[i] != expected[i]) return 0;
	return 1;
}

static int check_resources(void *module)
{
	const char *type = (const char *)10;
	const char *name = (const char *)73;
	if (!module) return 0;
	if (!matches(module, FindResourceExA(module, type, name, 0x409), "resource bytes", 14)) return 0;
	if (!matches(module, FindResourceExA(module, type, name, 0x407), "other language", 14)) return 0;
	if (!matches(module, FindResourceA(module, "ALPHA", "CUSTOM"), "other language", 14)) return 0;
	if (!matches(module, FindResourceA(module, "ZULU", "CUSTOM"), "resource bytes", 14)) return 0;
	void *empty = FindResourceA(module, (const char *)74, type);
	return empty && SizeofResource(module, empty) == 0;
}

int read_resources(void)
{
	if (!check_resources(GetModuleHandleA(0))) return 1;
	void *dll = LoadLibraryExA(".\\resources.dll", 0, 2);
	if (!check_resources(dll)) return 2;
	if (!FreeLibrary(dll)) return 3;
	return 73;
}

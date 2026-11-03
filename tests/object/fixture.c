extern int fixture_missing(void);
int fixture_data = 7;
int fixture_bss;
int fixture_common __attribute__((common));
static int fixture_local = 11;
__attribute__((weak)) int fixture_weak(void) { return 13; }
int fixture_text(void) { return fixture_missing() + fixture_data + fixture_bss + fixture_local; }

#if defined(__APPLE__) || defined(_M_IX86)
__asm__(".globl _fixture_absolute\n.set _fixture_absolute, 42");
#else
__asm__(".globl fixture_absolute\n.set fixture_absolute, 42");
#endif

extern char **environ;
extern void environment_snapshot(uintptr_t) __asm__("mehfn.runtimeSetEnvironment");
extern uintptr_t environment_string(uintptr_t) __asm__("mehfn.strFromCstring");
extern void environment_drop(uintptr_t) __asm__("mehfn.strRelease");
extern void environment_into(uintptr_t, uintptr_t) __asm__("mehfn.envGetInto");
extern void environment_reset(void) __asm__("mehfn.runtimeEnvShutdown");
extern int64_t native_environment(void) __asm__("formatprobe.RuntimeEnvironment");
extern int64_t reference_environment(void) __asm__("mehfn.RuntimeEnvironment");
void EnvironmentObserve(uint64_t value, int64_t expected) {
  const struct metadata_text *text = (const void *)(uintptr_t)value;
  if (!text || text->references != expected)
    abort();
}
static void runtime_environment_controls(void) {
  const char *entries[] = {"MEH_NATIVE_ENV_CHECK=v=µ", "MEH_NATIVE_ENV_EMPTY=", NULL};
  environment_snapshot((uintptr_t)entries);
  int64_t (*controls[])(void) = {native_environment, reference_environment};
  for (unsigned i = 0; i < sizeof controls / sizeof controls[0]; ++i) {
    environment_reset();
    int64_t result = controls[i]();
    if (result) {
      fprintf(stderr, "environment control %u failed: %lld\n", i, (long long)result);
      abort();
    }
  }
  environment_reset();
  const struct { const char *key, *text; uint64_t found; } cases[] = {
      {"MEH_NATIVE_ENV_CHECK", "v=µ", 1},
      {"MEH_NATIVE_ENV_EMPTY", "", 1},
      {"MEH_NATIVE_ENV_MISSING", "", 0}};
  for (unsigned i = 0; i < sizeof cases / sizeof cases[0]; ++i) {
    uint64_t result[] = {UINT64_MAX, UINT64_MAX};
    uintptr_t key = environment_string((uintptr_t)cases[i].key);
    environment_into((uintptr_t)result, key);
    const struct metadata_text *text = (const void *)(uintptr_t)result[0];
    size_t size = strlen(cases[i].text);
    if (!text || result[1] != cases[i].found || text->length != size ||
        memcmp(text->data, cases[i].text, size))
      abort();
    if (size && text->references != 1)
      abort();
    environment_drop(result[0]);
  }
  environment_reset();
  environment_snapshot((uintptr_t)environ);
}

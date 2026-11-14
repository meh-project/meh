extern char **environ;
extern void environment_snapshot(uintptr_t) __asm__("mehfn.runtimeSetEnvironment");
extern uintptr_t environment_string(uintptr_t) __asm__("mehfn.strFromCstring");
extern void environment_drop(uintptr_t) __asm__("mehfn.strRelease");
extern void environment_into(uintptr_t, uintptr_t) __asm__("mehfn.envGetInto");
extern void environment_reset(void) __asm__("mehfn.runtimeEnvShutdown");
extern int64_t native_environment(void) __asm__("formatprobe.RuntimeEnvironment");
extern int64_t reference_environment(void) __asm__("mehfn.RuntimeEnvironment");
extern uintptr_t native_environment_list(void) __asm__("formatprobe.EnvironmentEnumerate");
extern uintptr_t reference_environment_list(void) __asm__("mehfn.EnvironmentEnumerate");
extern void environment_list_release(uintptr_t,uintptr_t) __asm__("mehfn.listRelease");
struct environment_list {
  int32_t references;
  int64_t length, capacity;
  const uintptr_t *data;
};
void EnvironmentObserveList(uint64_t value, int64_t length, int64_t first_references) {
  const struct environment_list *list = (const void *)(uintptr_t)value;
  const struct metadata_text *first = list && list->length ? (const void *)list->data[0] : NULL;
  if (!list || list->references != 1 || list->length != length || !first ||
      first->references != first_references) {
    fprintf(stderr,"environment list: refs=%d length=%lld first=%d (expected 1/%lld/%lld)\n",
            list ? list->references : -1, list ? (long long)list->length : -1,
            first ? first->references : -1, (long long)length, (long long)first_references);
    abort();
  }
}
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
  const char *empty[] = {NULL};
  const char *unusual[] = {"no-separator", "=empty-key", "A=a=b", "A=duplicate", NULL};
  const char *const *snapshots[] = {entries, empty, unusual};
  uintptr_t (*enumerators[])(void) = {native_environment_list, reference_environment_list};
  for (unsigned i=0; i<sizeof snapshots/sizeof snapshots[0]; ++i) {
    environment_reset();
    environment_snapshot((uintptr_t)snapshots[i]);
    size_t count=0; while (snapshots[i][count]) ++count;
    for (unsigned j=0; j<sizeof enumerators/sizeof enumerators[0]; ++j) {
      uintptr_t value=enumerators[j]();
      const struct environment_list *list=(const void *)value;
      if (!list || list->references!=1 || list->length!=(int64_t)count) abort();
      for (size_t k=0; k<count; ++k) {
        const struct metadata_text *text=(const void *)list->data[k];
        size_t length=strlen(snapshots[i][k]);
        if (!text || text->references!=1 || text->length!=length ||
            memcmp(text->data,snapshots[i][k],length)) abort();
      }
      environment_list_release(value,(uintptr_t)environment_drop);
    }
  }
  environment_snapshot((uintptr_t)entries);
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

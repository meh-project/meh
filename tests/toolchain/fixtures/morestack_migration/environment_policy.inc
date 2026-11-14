struct environment_text {
  int32_t references;
  const char *data;
  uint64_t capacity, length;
};
static struct environment_text input = {INT32_MAX, "key", 0, 3};
static struct environment_text output = {INT32_MAX, "value", 0, 5};
uintptr_t environment_key, environment_value, environment_found, environment_marker, environment_operation;
extern void run_environment(void), environment_migrate(void);
struct environment_pair { uintptr_t value; _Bool present; };
struct environment_pair environment_get(uintptr_t key) __asm__("mehfn.envGet");
struct environment_pair environment_get(uintptr_t key) {
  if (key != (uintptr_t)&input) fail("environment input identity");
  environment_migrate();
  return (struct environment_pair){(uintptr_t)&output, 1};
}
struct environment_pair environment_set(uintptr_t key, uintptr_t value) __asm__("mehfn.runtimeEnvSet");
struct environment_pair environment_set(uintptr_t key, uintptr_t value) {
  if (key != (uintptr_t)&input || value != key) fail("environment set identities");
  environment_migrate();
  return (struct environment_pair){(uintptr_t)&output, 0};
}
struct environment_pair environment_unset(uintptr_t key) __asm__("mehfn.runtimeEnvUnset");
struct environment_pair environment_unset(uintptr_t key) { return environment_get(key); }
static unsigned retains, releases;
void environment_retain(uintptr_t value) __asm__("mehfn.strRetain");
void environment_retain(uintptr_t value) {
  if (value == (uintptr_t)&input) return;
  const struct environment_text *text = (const void *)value;
  if (!text || text->references != INT32_MAX || text->length != 5 ||
      memcmp(text->data, "value", 5)) fail("environment result retain");
  ++retains;
  environment_migrate();
}
void environment_release(uintptr_t value) __asm__("mehfn.strRelease");
void environment_release(uintptr_t value) {
  if (value) {
    const struct environment_text *text = (const void *)value;
    if (text->references != INT32_MAX) fail("environment immortal ownership");
    ++releases;
  }
}
int main(void) {
  unsigned failures = 0;
  for (environment_operation = 0; environment_operation < 3; ++environment_operation) {
  retains = 0; releases = 0;
  capacity = 65536; active = malloc(capacity);
  if (!active) fail("environment stack allocation");
  moving_top = (uintptr_t)active + capacity; moving_bait = moving_top - 128;
  limit = (uintptr_t)active; migrations = 0;
  memset(coro, 0, sizeof coro); memset(exec, 0, sizeof exec);
  coro[0] = (uintptr_t)exec; current_coro = (uintptr_t)coro;
  environment_key = (uintptr_t)&input;
  run_environment();
  const struct environment_text *text = (const void *)environment_value;
  unsigned expected_moves =
#ifdef NATIVE_ENVIRONMENT
      1;
#else
      2;
#endif
  if (migrations != expected_moves || environment_found != (environment_operation != 1) ||
      environment_marker != moving_bait || exec[ROOT_OFFSET / 8] ||
      !text || text->length != 5 || memcmp(text->data, "value", 5) ||
      retains != 1 || releases < 2) {
    fprintf(stderr, "runtime environment frames: result or marker changed (moves=%u operation=%lu found=%llx roots=%llx)\n",
            migrations, (unsigned long)environment_operation, (unsigned long long)environment_found,
            (unsigned long long)exec[ROOT_OFFSET / 8]);
    ++failures;
  }
  free(active);
  for (unsigned i = 0; i < migrations; ++i) free(retired_stacks[i]);
  }
  if (failures) return 1;
  puts("environment publication preserves stack addresses across migration");
  return 0;
}

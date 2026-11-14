extern void run_map(uintptr_t);
extern void map_callback(void);
void grow_map(uintptr_t map) __asm__("mehfn.mapGrow");
void grow_map(uintptr_t map) {
  (void)map;
  fail("unexpected map growth");
}
void nil_map(uintptr_t text) __asm__("mehfn.mapNilDeref");
void nil_map(uintptr_t text) {
  (void)text;
  fail("unexpected nil map");
}
int main(void) {
  uint64_t hashes[16] = {0}, keys[16] = {0}, values[16] = {0};
  uint64_t hash = UINT64_C(1469598103934665603), key = 7;
  for (unsigned i = 0; i < 8; ++i) {
    hash ^= ((const unsigned char *)&key)[i];
    hash *= UINT64_C(1099511628211);
  }
  ++hash;
  unsigned index = hash & 15;
  hashes[index] = hash;
  keys[index] = key;
  values[index] = 11;
  uintptr_t map[] = {1,
                     8,
                     8,
                     0,
                     1,
                     16,
                     (uintptr_t)hashes,
                     (uintptr_t)keys,
                     (uintptr_t)values,
                     0,
                     (uintptr_t)map_callback};
  capacity = 65536;
  active = malloc(capacity);
  if (!active)
    fail("stack allocation");
  moving_top = (uintptr_t)active + capacity;
  moving_bait = moving_top - 128;
  limit = (uintptr_t)active;
  migrations = 0;
  memset(coro, 0, sizeof coro);
  memset(exec, 0, sizeof exec);
  coro[0] = (uintptr_t)exec;
  current_coro = (uintptr_t)coro;
  run_map((uintptr_t)map);
  if (migrations != 1 || keys[index] != 7 || values[index] != moving_bait ||
      exec[ROOT_OFFSET / 8]) {
    fprintf(stderr,
            "runtime map frames: replacement pointers or numeric payload "
            "changed (moves=%u key=%llx value=%llx expected=%llx roots=%llx)\n",
            migrations, (unsigned long long)keys[index],
            (unsigned long long)values[index], (unsigned long long)moving_bait,
            (unsigned long long)exec[ROOT_OFFSET / 8]);
    return 1;
  }
  free(active);
  puts("map replacement preserves stack addresses across callback migration");
  return 0;
}
void unused_map_string(uintptr_t value) __asm__("mehfn.strRelease");
void unused_map_string(uintptr_t value) {
  (void)value;
  fail("unexpected string release");
}

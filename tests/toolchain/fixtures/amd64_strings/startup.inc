extern int64_t StartupFirstRead(void) __asm__("strings.StartupFirstRead");
extern int64_t StartupNumber(void) __asm__("strings.StartupNumber");
extern uint64_t StartupValues(void) __asm__("strings.StartupValues");
extern void StartupClear(void) __asm__("strings.StartupClear");
static unsigned startup_events;
void StartupStep(int64_t value) {
  const int64_t order[] = {11, 23, 29, 41};
  const unsigned allocated[] = {4, 9, 10, 11};
  if (startup_events >= 4 || value != order[startup_events] ||
      count != allocated[startup_events] || freed || StartupNumber() != 68 ||
      StartupFirstRead() != (startup_events ? 11 : 0))
    fail("global constructor order/publication");
  ++startup_events;
  CLOBBER();
}
static void startup_controls(void) {
  if (startup_events != 4)
    fail("constructors must run before C main, including unread values");
  if (count != 12 || freed)
    fail("global constructor allocation parity");
  uint64_t result = StartupValues();
  if (result) {
    fprintf(stderr, "startup values: %llu\n", (unsigned long long)result);
    fail("global constructor values");
  }
  StartupClear();
  if (count != 12 || freed != count || startup_events != 4)
    fail("global constructor lifetime");
  for (unsigned i = 0; i < count; ++i)
    free(blocks[i]);
  count = freed = 0;
}

struct runtime_leak_stats { int64_t count, bytes; };
extern struct runtime_leak_stats
runtime_leak_stats(int64_t) __asm__("mehfn.leakKindStats");
extern void runtime_register(uint64_t, int64_t, int64_t) __asm__("mehfn.leakRegister");
extern void runtime_unregister(uint64_t) __asm__("mehfn.leakUnregister");
extern int64_t runtime_declared_shadow(void) __asm__("declaredshadow.Run");
#define RUNTIME_DECL(prefix, symbol) \
extern void prefix##Register(uint64_t, int64_t, int64_t) __asm__(symbol "RuntimeRegister"); \
extern void prefix##Unregister(uint64_t) __asm__(symbol "RuntimeUnregister"); \
extern int64_t prefix##Shadow(void) __asm__(symbol "RuntimeIntrinsicShadow"); \
extern int64_t prefix##Calendar(int64_t, int64_t) __asm__(symbol "RuntimeCalendar"); \
extern int64_t prefix##Parts(int64_t, int64_t) __asm__(symbol "RuntimeCalendarParts"); \
extern int64_t prefix##Year(int64_t) __asm__(symbol "RuntimeCanonicalYear"); \
extern _Bool prefix##Missing(int64_t) __asm__(symbol "RuntimeTaskMissing"); \
extern _Bool prefix##TaskPrecedence(void) __asm__(symbol "RuntimeTaskPrecedence"); \
extern void prefix##Abort(int64_t) __asm__(symbol "RuntimeAbort"); \
extern void prefix##StringTrap(int64_t) __asm__(symbol "RuntimeStringTrap"); \
extern void prefix##Stderr(int64_t) __asm__(symbol "RuntimeRawStderr")
RUNTIME_DECL(native_runtime, "formatprobe.");
RUNTIME_DECL(reference_runtime, "mehfn.");
#undef RUNTIME_DECL
static void runtime_stats_check(struct runtime_leak_stats before, int64_t count,
                                int64_t bytes) {
  struct runtime_leak_stats now = runtime_leak_stats(3);
  if (now.count != before.count + count || now.bytes != before.bytes + bytes)
    abort();
}
static void runtime_intrinsic_controls(void) {
  if (!native_runtimeTaskPrecedence() || !reference_runtimeTaskPrecedence())
    abort();
  const int64_t absent_ids[]={-1,2147483647LL};
  for(unsigned i=0;i<sizeof absent_ids/sizeof absent_ids[0];++i)
    if(!native_runtimeMissing(absent_ids[i]) || !reference_runtimeMissing(absent_ids[i]))
      abort();
  void (*aborts[])(int64_t) = {native_runtimeAbort, reference_runtimeAbort};
  void (*traps[])(int64_t) = {native_runtimeStringTrap, reference_runtimeStringTrap};
  void (*writers[])(int64_t) = {native_runtimeStderr, reference_runtimeStderr};
  const char raw[] = "raw!\n";
  for (unsigned i = 0; i < sizeof aborts / sizeof aborts[0]; ++i) {
    process_control(aborts[i], 0, 0, "", 2, SIGABRT, 0);
    process_control(traps[i], -1, 0,
                    "runtime: nil dereference (string index)\nruntime: backtrace:\n",
                    2, SIGABRT, 1);
    process_control(writers[i], (intptr_t)raw, 0, raw, 2, 0, 0);
  }
  if (runtime_declared_shadow() != 37)
    abort();
  void (*registers[])(uint64_t, int64_t, int64_t) = {
      native_runtimeRegister, reference_runtimeRegister};
  void (*unregisters[])(uint64_t) = {
      native_runtimeUnregister, reference_runtimeUnregister};
  unsigned char first, second;
  uint64_t a = (uintptr_t)&first, b = (uintptr_t)&second;
  for (unsigned i = 0; i < sizeof registers / sizeof registers[0]; ++i) {
    struct runtime_leak_stats before = runtime_leak_stats(3);
    registers[i](0, 3, 99);
    unregisters[i](0);
    unregisters[i](a);
    runtime_stats_check(before, 0, 0);
    registers[i](a, 3, 37);
    runtime_stats_check(before, 1, 37);
    runtime_register(b, 3, 71);
    runtime_stats_check(before, 2, 108);
    unregisters[i](a); /* Remove a provider entry behind its current head. */
    runtime_stats_check(before, 1, 71);
    runtime_unregister(b);
    runtime_stats_check(before, 0, 0);
    runtime_register(a, 3, 13);
    unregisters[i](a); /* Remove a C/provider-created head from native code. */
    runtime_stats_check(before, 0, 0);
    registers[i](b, 3, 17);
    runtime_unregister(b); /* Remove a native-created head from C. */
    runtime_stats_check(before, 0, 0);
  }
  if (native_runtimeShadow() != 37 || reference_runtimeShadow() != 37)
    abort();
  const int64_t epochs[] = {-2203977601LL, -1, 0, 951827696, 2147483647LL};
  for (unsigned i = 0; i < sizeof epochs / sizeof epochs[0]; ++i) {
    int64_t epoch = epochs[i];
    for (int64_t field = 0; field < 8; ++field) {
      int64_t expected = reference_runtimeCalendar(epoch, field);
      if (native_runtimeCalendar(epoch, field) != expected ||
          native_runtimeParts(epoch, field) != expected ||
          reference_runtimeParts(epoch, field) != expected)
        abort();
    }
    if (native_runtimeYear(epoch) != reference_runtimeYear(epoch) ||
        native_runtimeYear(epoch) != reference_runtimeCalendar(epoch, 0))
      abort();
  }
}

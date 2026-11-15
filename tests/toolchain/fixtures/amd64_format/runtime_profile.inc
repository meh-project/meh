extern uintptr_t profiler_samples __asm__("var.profileSamples");
extern int64_t profiler_enabled __asm__("var.profileEnabled");
extern void profiler_sdk_stop(void) __asm__("mehfn.profileDisable");
extern void native_profiler_stop(void) __asm__("formatprobe.ProfilerStop");
extern void reference_profiler_stop(void) __asm__("mehfn.ProfilerStop");
static void profiler_controls(void) {
  /* These are observations of private SDK state, not client imports. No
     timer is installed: stop must preserve the sample allocation for shutdown. */
  if(profiler_samples || profiler_enabled) abort();
  void (*stops[])(void)={native_profiler_stop,reference_profiler_stop,profiler_sdk_stop};
  for(unsigned i=0;i<sizeof stops/sizeof stops[0];++i) {
    profiler_enabled=17; stops[i]();
    if(profiler_samples || profiler_enabled!=17) abort();
    uintptr_t samples=buffer_alloc(8); profiler_samples=samples; profiler_enabled=29;
    stops[i](); if(profiler_samples!=samples || profiler_enabled) abort();
    profiler_enabled=37; stops[i]();
    if(profiler_samples!=samples || profiler_enabled) abort();
    profiler_samples=0; buffer_raw_free(samples);
  }
}

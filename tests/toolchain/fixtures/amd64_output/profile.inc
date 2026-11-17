#include <stdatomic.h>
#include <sys/time.h>
extern void StopProfiler(int64_t) __asm__(OUTPUT_PREFIX "StopProfiler");
extern void ScalarStopProfiler(int64_t) __asm__(OUTPUT_PREFIX "ScalarStopProfiler");
extern void source_profile_stop(void) __asm__("mehfn.profileDisable");
extern int64_t meh_profile_install(int64_t);
extern void meh_profile_disable(void);
extern _Atomic uintptr_t profile_samples __asm__("var.profileSamples");
extern _Atomic int64_t profile_count __asm__("var.profileCount");
extern _Atomic int64_t profile_capacity __asm__("var.profileCapacity");
extern _Atomic int64_t profile_dropped __asm__("var.profileDropped");
extern _Atomic int64_t profile_enabled __asm__("var.profileEnabled");
static __attribute__((noinline)) void profile_direct_stop(void) {
 void *volatile frame=__builtin_frame_address(0);(void)frame;
 unsigned before=migrations;
 if(limit) limit=(uintptr_t)__builtin_frame_address(0);
 source_profile_stop();
 if(limit && migrations==before) fail("profiler stop did not grow its stack");
}
static void profile_timer(bool armed) {
 struct itimerval timer;
 if(getitimer(ITIMER_PROF,&timer)) fail("profiler timer query");
 if(armed ? timer.it_interval.tv_sec!=60 || timer.it_interval.tv_usec || !timer.it_value.tv_sec :
    timer.it_value.tv_sec || timer.it_value.tv_usec || timer.it_interval.tv_sec || timer.it_interval.tv_usec)
  fail("profiler timer state");
}
static void profile_stop(unsigned mode) {
 if(mode==1) profile_direct_stop();
 else if(mode==2) ScalarStopProfiler(40);
 else StopProfiler(40);
}
void output_profile(void) {
 void *volatile frame=__builtin_frame_address(0);(void)frame;
 struct sigaction previous;
 if(sigaction(SIGPROF,NULL,&previous)) fail("profiler signal query");
 for(unsigned direct=0;direct<3;++direct) {
  /* Without a sampler, the public stop must leave an unrelated timer alone. */
  if(meh_profile_install(60000000)) fail("profiler empty installation");
  profile_stop(direct);
  profile_timer(true);meh_profile_disable();
  uint64_t *buffer=calloc(10,sizeof *buffer);if(!buffer) fail("profiler sample buffer");
  buffer[0]=UINT64_C(0xfedcba9876543210);buffer[9]=buffer[0];
  profile_samples=(uintptr_t)&buffer[1];profile_capacity=8;
  profile_count=0;profile_dropped=9;profile_enabled=1;
  if(meh_profile_install(60000000) || raise(SIGPROF)) fail("profiler sample installation");
  if(profile_count!=1 || !buffer[1]) fail("profiler did not capture a sample");
  uint64_t captured=buffer[1];
  profile_stop(direct);
  profile_timer(false);
  if(profile_enabled || profile_samples!=(uintptr_t)&buffer[1] || profile_capacity!=8 || profile_count!=1 ||
     profile_dropped!=9 || buffer[1]!=captured || buffer[0]!=UINT64_C(0xfedcba9876543210) || buffer[9]!=buffer[0])
   fail("profiler stop discarded captured state");
  if(raise(SIGPROF) || profile_count!=1) fail("profiler sampled after stop");
  profile_stop(direct);
  profile_timer(false);
  if(profile_samples!=(uintptr_t)&buffer[1] || buffer[1]!=captured || profile_count!=1) fail("profiler repeated stop");
  profile_samples=0;profile_capacity=0;profile_count=0;profile_dropped=0;free(buffer);
 }
 if(sigaction(SIGPROF,&previous,NULL)) fail("profiler signal restoration");
}

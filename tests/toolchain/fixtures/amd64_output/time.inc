#include <time.h>
#include <sys/resource.h>
extern int64_t PeakResidentBytes(int64_t) __asm__(OUTPUT_PREFIX "PeakResidentBytes");
extern int64_t RunTime(int64_t) __asm__(OUTPUT_PREFIX "RunTime");
extern void TimeSleep(int64_t) __asm__(OUTPUT_PREFIX "TimeSleep");
extern int64_t source_nano(void) __asm__("mehfn.nano");
extern int64_t source_now(void) __asm__("mehfn.now");
extern int64_t source_clock(void) __asm__("mehfn.clock");
static unsigned time_mode,time_clocks,time_sleeps;
static int64_t output_time_syscall(uint64_t number,uint64_t a0,uint64_t a1,uint64_t a2,uint64_t a3,uint64_t a4,uint64_t a5) {
 if(!time_mode) return output_kernel_syscall(number,a0,a1,a2,a3,a4,a5);
 if(number==CLOCK_SYSCALL) {
  ++time_clocks;
  if(time_mode==3) return -22;
  if(a0!=MONOTONIC_CLOCK || !a1) fail("sleep used the wrong clock or timespec");
  int64_t *value=(void *)(uintptr_t)a1;
  value[0]=0;value[1]=(time_clocks==1 ? 100 : (time_mode==2 ? 103 : 101))*INT64_C(1000000);
  return 0;
 }
 ++time_sleeps;
 int64_t *value=(void *)(uintptr_t)a0;
 int64_t wanted=time_sleeps==1 ? 3000000 : 2000000;
 if(!value || value[0]!=0 || value[1]!=wanted || time_sleeps>2) fail("sleep retry duration");
 return time_sleeps==1 ? -4 : 0;
}
static int64_t posix_nanoseconds(unsigned which) {
 struct timespec value;
 if(clock_gettime(which==2 ? CLOCK_MONOTONIC : CLOCK_REALTIME,&value)) fail("POSIX clock query");
 return (int64_t)value.tv_sec*INT64_C(1000000000)+value.tv_nsec;
}
static __attribute__((noinline)) void time_c_call(unsigned which) {
 void *volatile frame=__builtin_frame_address(0);(void)frame;
 int64_t before=posix_nanoseconds(which);
 unsigned moves=migrations;
 if(limit) limit=(uintptr_t)__builtin_frame_address(0);
 int64_t actual=which==0 ? source_nano() : (which==1 ? source_now() : source_clock());
 if(limit && migrations==moves) fail("time entry did not grow its stack");
 int64_t after=posix_nanoseconds(which),scale=which==0 ? 1 : (which==1 ? 1000000000 : 1000000);
 if(actual<before/scale || actual>after/scale) fail("time units or signed result differ from POSIX");
}
void output_time(void) {
 void *volatile frame=__builtin_frame_address(0);(void)frame;
 struct rusage before,after;
 if(getrusage(RUSAGE_SELF,&before)) fail("peak RSS before");
 int64_t resident=PeakResidentBytes(40);
 if(getrusage(RUSAGE_SELF,&after) || resident<=0 || resident%1024 ||
    resident<(int64_t)before.ru_maxrss*1024 || resident>(int64_t)after.ru_maxrss*1024) fail("peak RSS bytes on moving stack");
 if(RunTime(40)) fail("recursive time calls");
 for(unsigned which=0;which<3;++which) time_c_call(which);
 time_mode=1;time_clocks=0;time_sleeps=0;
 TimeSleep(0);TimeSleep(-1);TimeSleep(INT64_MIN);
 if(time_clocks || time_sleeps) fail("non-positive sleep made a syscall");
 for(unsigned mode=1;mode<=2;++mode) {
  time_mode=mode;time_clocks=0;time_sleeps=0;
  TimeSleep(3);
  if(time_clocks!=2 || time_sleeps!=(mode==1 ? 2u : 1u)) fail("sleep interruption or elapsed deadline");
 }
 time_mode=3;time_clocks=0;time_sleeps=0;
 if(source_nano()!=0 || source_now()!=0 || source_clock()!=0 || time_clocks!=3 || time_sleeps) fail("failed clock query");
 time_mode=0;
}

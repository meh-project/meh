#include <stdint.h>
#include <stdio.h>
struct stats {int64_t count,bytes;};
extern void environment_set(uint64_t) __asm__("mehfn.runtimeSetEnvironment");
extern void environment_shutdown(void) __asm__("mehfn.runtimeEnvShutdown");
extern void leak_enable(void) __asm__("mehfn.leakEnable");
extern struct stats leak_stats(int64_t) __asm__("mehfn.leakKindStats");
extern int64_t EnvironmentProbe(void) __asm__("environment.EnvironmentProbe");
int main(void) {
 static const char *initial[]={"BASE=v=µ","EMPTY=",NULL};
 leak_enable();environment_set((uintptr_t)initial);
 int64_t result=EnvironmentProbe();
 if(result) {fprintf(stderr,"imported environment result=%lld\n",(long long)result);return 1;}
 environment_set(0);environment_shutdown();
 for(int64_t kind=0;kind<5;++kind) {
  struct stats stats=leak_stats(kind);
  if(stats.count || stats.bytes) {fprintf(stderr,"imported environment leak kind=%lld\n",(long long)kind);return 2;}
 }
 puts("native imported environment: lookup, mutation, snapshots, validation and lifetime pass");
 return 0;
}

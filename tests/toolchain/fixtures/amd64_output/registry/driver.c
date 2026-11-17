#define _POSIX_C_SOURCE 200809L
#include <stdint.h>
#include <stdio.h>
#include <pthread.h>
#include <stdatomic.h>
#include <sched.h>
struct stats {int64_t count,bytes;};
extern void leak_enable(void) __asm__("mehfn.leakEnable");
extern void registry_register(uint64_t,int64_t,int64_t) __asm__("mehfn.leakRegister");
extern void registry_resize(uint64_t,int64_t) __asm__("mehfn.leakResize");
extern void registry_unregister(uint64_t) __asm__("mehfn.leakUnregister");
extern struct stats leak_stats(int64_t) __asm__("mehfn.leakKindStats");
extern void descriptor_lock(void) __asm__("mehfn.syscallDescriptorLock");
extern void descriptor_unlock(void) __asm__("mehfn.syscallDescriptorUnlock");
static pthread_barrier_t phase;
static atomic_uint inside,failures,counter;
static void *worker(void *argument) {
 uintptr_t index=(uintptr_t)argument,key=index*8+3;
 for(unsigned step=0;step<128;++step) {
  descriptor_lock();
  if(atomic_fetch_add(&inside,1)) atomic_fetch_add(&failures,1);
  sched_yield();
  registry_register(key,-92,(int64_t)index+1);
  atomic_fetch_add(&counter,1);atomic_fetch_sub(&inside,1);
  descriptor_unlock();
  pthread_barrier_wait(&phase);pthread_barrier_wait(&phase);
  registry_resize(key,2*((int64_t)index+1));
  pthread_barrier_wait(&phase);pthread_barrier_wait(&phase);
  registry_unregister(key);
  pthread_barrier_wait(&phase);pthread_barrier_wait(&phase);
 }
 return NULL;
}
int main(void) {
 pthread_t threads[4];leak_enable();
 descriptor_lock();descriptor_unlock();
 if(pthread_barrier_init(&phase,NULL,5)) return 1;
 for(uintptr_t index=0;index<4;++index) if(pthread_create(&threads[index],NULL,worker,(void *)index)) return 1;
 for(unsigned step=0;step<128;++step) for(unsigned operation=0;operation<3;++operation) {
  pthread_barrier_wait(&phase);
  struct stats value=leak_stats(-92);
  int64_t count=operation==2 ? 0 : 4,bytes=operation==0 ? 10 : (operation==1 ? 20 : 0);
  if(value.count!=count || value.bytes!=bytes) {fprintf(stderr,"registry concurrency phase=%u count=%lld bytes=%lld\n",operation,(long long)value.count,(long long)value.bytes);return 3;}
  pthread_barrier_wait(&phase);
 }
 for(unsigned index=0;index<4;++index) if(pthread_join(threads[index],NULL)) return 2;
 if(inside || failures || counter!=4*128) return 5;
 if(pthread_barrier_destroy(&phase)) return 4;
 puts("native registry concurrency: independent TLS, registration, resize and removal pass");
 return 0;
}

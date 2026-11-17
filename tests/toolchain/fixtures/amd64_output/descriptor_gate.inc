extern void descriptor_lock(void) __asm__("mehfn.syscallDescriptorLock");
extern void descriptor_unlock(void) __asm__("mehfn.syscallDescriptorUnlock");
extern void DescriptorGate(int64_t,bool) __asm__(OUTPUT_PREFIX "DescriptorGate");
static __attribute__((noinline)) void descriptor_direct_lock(void) {
 void *volatile frame=__builtin_frame_address(0);(void)frame;
 unsigned before=migrations;
 if(limit) limit=(uintptr_t)__builtin_frame_address(0);
 descriptor_lock();
 if(limit && migrations==before) fail("descriptor acquisition did not grow its stack");
}
static __attribute__((noinline)) void descriptor_direct_unlock(void) {
 void *volatile frame=__builtin_frame_address(0);(void)frame;
 unsigned before=migrations,before_queries=queries;
 if(limit) limit=(uintptr_t)__builtin_frame_address(0);
 descriptor_unlock();
 if(migrations!=before || queries!=before_queries) fail("descriptor release queried or grew its stack");
}
void output_descriptor_gate(void) {
 void *volatile frame=__builtin_frame_address(0);(void)frame;
 for(unsigned direct=0;direct<2;++direct) {
  if(direct) descriptor_direct_lock();else DescriptorGate(40,false);
  /* Allocation uses the other lock word and must remain usable in the gate. */
  struct output_string *value=string_new((uintptr_t)"gate",4);
  string_release((uintptr_t)value);
  descriptor_direct_unlock();
  descriptor_direct_lock();DescriptorGate(40,true);
 }
 descriptor_direct_lock();
 pid_t child=fork();if(child<0) fail("descriptor fork");
 if(!child) {
  unsigned before=migrations,before_queries=queries;
  descriptor_unlock();
  _Exit(migrations==before && queries==before_queries ? 0 : 91);
 }
 int status;
 if(waitpid(child,&status,0)!=child || !WIFEXITED(status) || WEXITSTATUS(status)) fail("inherited descriptor release");
 descriptor_direct_unlock();
 descriptor_direct_lock();descriptor_direct_unlock();
}

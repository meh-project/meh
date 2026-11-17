#if !defined(OUTPUT_BAD_ENTRY) && !defined(OUTPUT_RETURNING_EXIT)
#include <stdatomic.h>
#include <sys/resource.h>
extern uintptr_t allocator_lock __asm__("var.allocLock");
extern void allocator_init(void) __asm__("mehfn.allocInit");
extern void diagnostic_uint(uint64_t) __asm__("mehfn.trapWriteUint");
extern void diagnostic_oom(void) __asm__("mehfn.meh_oom");
static void output_oom_cases(void) {
 static const uint64_t values[]={0,1,9,10,99,100,UINT32_MAX,UINT64_C(9223372036854775808),UINT64_MAX};
 static const char expected[]="0\n1\n9\n10\n99\n100\n4294967295\n9223372036854775808\n18446744073709551615\n";
 static const char heading[]="runtime: out of memory\nruntime: backtrace:\n  #0 at ";
 allocator_init();
 for(unsigned mode=0;mode<2;++mode) {
  int capture[2];if(pipe(capture)) fail("OOM capture pipe");
  pid_t child=fork();if(child<0) fail("OOM fork");
  if(!child) {
   close(capture[0]);if(dup2(capture[1],2)<0) _Exit(90);close(capture[1]);
   const struct rlimit core={0,0};if(setrlimit(RLIMIT_CORE,&core)) _Exit(91);
   alarm(5);
   /* Model an allocation failure inside the allocator's critical section.
      The child owns a private copy of this lock page after fork(). */
   atomic_store_explicit((_Atomic uint32_t *)allocator_lock,1,memory_order_seq_cst);
   if(mode==1) { diagnostic_oom();_Exit(92); }
   for(unsigned i=0;i<sizeof values/sizeof values[0];++i) {
    diagnostic_uint(values[i]);if(write(2,"\n",1)!=1) _Exit(93);
   }
   _Exit(0);
  }
  close(capture[1]);char text[512];size_t size=read_all(capture[0],text,sizeof text);close(capture[0]);
  int status;if(waitpid(child,&status,0)!=child) fail("OOM wait");
  if(mode==0) {
   if(!WIFEXITED(status) || WEXITSTATUS(status) || size!=sizeof expected-1 || memcmp(text,expected,size))
    fail("allocation-free diagnostic integer formatting");
  } else {
   size_t prefix=sizeof heading-1;
   if(!WIFSIGNALED(status) || WTERMSIG(status)!=SIGABRT || size<=prefix+1 || memcmp(text,heading,prefix) || text[size-1]!='\n')
    fail("OOM must print its backtrace and abort with the allocator locked");
   for(size_t i=prefix;i+1<size;++i) if(text[i]<'0' || text[i]>'9') fail("OOM backtrace address");
  }
 }
}
#endif

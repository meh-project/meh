extern int64_t output_kernel_syscall(uint64_t,uint64_t,uint64_t,uint64_t,uint64_t,uint64_t,uint64_t) __asm__("meh_syscall6");
int64_t __wrap_meh_syscall6(uint64_t number,uint64_t a0,uint64_t a1,uint64_t a2,uint64_t a3,uint64_t a4,uint64_t a5) {
 if(calendar_mode && (number==OPEN_SYSCALL || number==READ_SYSCALL || number==CLOSE_SYSCALL)) return output_calendar_syscall(number,a0,a1,a2,a3,a4,a5);
 if(number==CLOCK_SYSCALL || number==SLEEP_SYSCALL) return output_time_syscall(number,a0,a1,a2,a3,a4,a5);
 if(fault_enabled && number==WRITE_SYSCALL) {
  if(a0==2) {
   static const char message[]="runtime: print write failed\n";
   ++fault_error_calls;
   if(fault_mode==2) return 0;
   if(fault_mode==1 && fault_error_calls==1) return -4;
   size_t left=sizeof message-1-fault_error_progress;
   if(a2!=left || memcmp((void *)(uintptr_t)a1,message+fault_error_progress,left)) fail("writer diagnostic bytes or progress");
   size_t used=fault_mode==1 && left>5 ? 5 : left;
   fault_error_progress+=used;
   return (int64_t)used;
  }
  ++fault_data_calls;
  if(a0!=fault_fd || (fault_mode==4 ? a2!=fault_count : a2!=7-fault_progress)) fail("writer scalar words or count");
  if(limit && (a1<(uintptr_t)active || a1+a2*(fault_mode!=4)>moving_top)) fail("writer caller bytes not relocated");
  if(fault_mode==1 || fault_mode==4) return -9;
  if(fault_mode==2) return 0;
  if(fault_mode==0 && fault_data_calls==1) return -4;
  size_t used=a2>2 ? 2 : (size_t)a2;
  if(memcmp((void *)(uintptr_t)a1,&"C\0path\n"[fault_progress],used)) fail("writer bytes after partial output");
  fault_progress+=used;
  return (int64_t)used;
 }
 if(fault_enabled && number==EXIT_SYSCALL) {
  size_t expected=fault_mode==2 ? 0 : sizeof("runtime: print write failed\n")-1;
  if(a0!=1 || !fault_data_calls || !fault_error_calls || fault_error_progress!=expected) fail("writer failure termination");
 }
 return output_kernel_syscall(number,a0,a1,a2,a3,a4,a5);
}
#if !defined(OUTPUT_BAD_ENTRY) && !defined(OUTPUT_RETURNING_EXIT)
static void output_fault_cases(void) {
 unsigned moving_end=2;
#ifdef OUTPUT_LLVM_CONTROL
 moving_end=1;
#endif
 for(unsigned moving=0;moving<moving_end;++moving) for(unsigned mode=0;mode<6;++mode) {
  pid_t child=fork(); if(child<0) fail("writer fault fork");
  if(!child) {
   fault_enabled=true; fault_mode=mode;
   if(moving) {
    capacity=65536; active=malloc(capacity); if(!active) fail("writer fault stack");
    moving_top=(uintptr_t)active+capacity; limit=moving_top-1024;
    output_coro[0]=(uintptr_t)output_exec; output_current=(uintptr_t)output_coro;
    output_stack_bounds(); run_stack_bytes();
   } else output_stack_bytes();
   if(mode==0) { if(fault_progress!=7 || fault_data_calls<4 || fault_error_calls) fail("short-write or EINTR handling"); }
   else if(mode==3 || mode==5) { if(fault_data_calls || fault_error_calls) fail("empty writer made a syscall"); }
   else fail("failed writer returned");
   fault_enabled=false; limit=0; output_current=0;
   check_empty(); if(moving && !migrations) fail("writer fault did not grow its stack");
   free(active); _Exit(0);
  }
  int status; if(waitpid(child,&status,0)!=child) fail("writer fault wait");
  unsigned expected=(mode==0 || mode==3 || mode==5) ? 0 : 1;
  if(!WIFEXITED(status) || WEXITSTATUS(status)!=expected) {
   fprintf(stderr,"writer fault mode=%u moving=%u status=%x\n",mode,moving,status);
   fail("writer partial output, interruption or failure");
  }
 }
}
#endif

#include <unistd.h>
#include <sys/wait.h>
#include <stdbool.h>
#include <signal.h>
#ifndef OUTPUT_PREFIX
#define OUTPUT_PREFIX "output."
#endif
extern void RunOutput(int64_t) __asm__(OUTPUT_PREFIX "RunOutput");
extern void OutputValues(void) __asm__(OUTPUT_PREFIX "OutputValues");
extern void OutputExit(int64_t) __asm__(OUTPUT_PREFIX "OutputExit");
extern void run_output(int64_t),run_values(void),run_exit(int64_t),run_stack_bytes(void),run_c_renderer(void);
extern void run_arguments(void);
void output_arguments(void);
extern void run_environment(void);
void output_environment(void);
extern void run_registry(void);
void output_registry(void);
extern void run_time(void);
void output_time(void);
extern void run_bytes(void);
void output_bytes(void);
extern void run_calendar(void);
void output_calendar(void);
extern void run_descriptor_gate(void);
void output_descriptor_gate(void);
extern void run_embedded(void);
void output_embedded(void);
extern void run_profile(void);
void output_profile(void);
extern void run_records(void);
void output_records(void);
extern void run_channels(void);
void output_channels(void);
extern void run_crypto(void);
void output_crypto(void);
static unsigned calendar_mode;
static int64_t output_calendar_syscall(uint64_t,uint64_t,uint64_t,uint64_t,uint64_t,uint64_t,uint64_t);
static int64_t output_time_syscall(uint64_t,uint64_t,uint64_t,uint64_t,uint64_t,uint64_t,uint64_t);
extern void source_write(int64_t,uint64_t,int64_t) __asm__("mehfn.runtimeWriteLiteral");
extern void leak_enable(void) __asm__("mehfn.leakEnable");
extern void environment_shutdown(void) __asm__("mehfn.runtimeEnvShutdown");
extern void environment_set(uint64_t) __asm__("mehfn.runtimeSetEnvironment");
extern bool output_ansi(int64_t) __asm__("mehfn.fmtDestinationAnsi");
struct output_string { int32_t refs; const char *data; int64_t capacity,length; };
extern struct output_string *string_new(uint64_t,int64_t) __asm__("mehfn.strNew");
extern void string_retain(uint64_t) __asm__("mehfn.strRetain");
extern void string_release(uint64_t) __asm__("mehfn.strRelease");
extern struct output_string *source_render(struct output_string *,void *,void *,void *,void *,void *,bool) __asm__("mehfn.fmtRender");
struct output_stats { int64_t count,bytes; };
extern struct output_stats leak_stats(int64_t) __asm__("mehfn.leakKindStats");
static uintptr_t output_coro[(CORO_SIZE+7)/8],output_exec[(EXEC_SIZE+7)/8];
static uintptr_t output_current;
static bool fault_enabled;
static unsigned fault_mode,fault_data_calls,fault_error_calls;
static size_t fault_progress,fault_error_progress;
static uint64_t fault_fd,fault_count;
#if !defined(OUTPUT_BAD_ENTRY) && !defined(OUTPUT_RETURNING_EXIT)
static void output_fault_cases(void);
static void output_oom_cases(void);
#endif
uintptr_t __wrap_meh_tls_coro_get(void) { return output_current; }
static void output_stack_bounds(void) {
 output_exec[STACK_OFFSET/8]=(uintptr_t)active;
 output_exec[COMMITTED_OFFSET/8]=(uintptr_t)active;
 output_exec[RESERVATION_OFFSET/8]=capacity;
 *(uint32_t *)((uintptr_t)output_exec+ARENA_OFFSET)=1;
 output_exec[USABLE_OFFSET/8]=capacity;
}
void output_stack_bytes(void) {
 void *volatile frame=__builtin_frame_address(0); (void)frame;
 const char bytes[]={'C',0,'p','a','t','h','\n'};
 if(fault_enabled) {
  fault_fd=fault_mode==4 && limit ? moving_top-64 : 1;
  fault_count=fault_mode==4 && limit ? moving_top-128 : sizeof bytes;
  if(fault_mode==3) source_write((int64_t)fault_fd,(uintptr_t)bytes,-7);
  else if(fault_mode==5) source_write((int64_t)fault_fd,0,0);
  else source_write((int64_t)fault_fd,(uintptr_t)bytes,(int64_t)fault_count);
  return;
 }
 source_write(1,(uintptr_t)bytes,sizeof bytes);
}
void output_c_renderer(void) {
 void *volatile frame=__builtin_frame_address(0); (void)frame;
 const char *text="{red}x{@}";
 struct output_string *format=string_new((uintptr_t)text,(int64_t)strlen(text));
 for(unsigned strip=0;strip<2;++strip) {
  string_retain((uintptr_t)format);
  struct output_string *result=source_render(format,NULL,NULL,NULL,NULL,NULL,(bool)strip);
  const char *expected=strip ? "x" : "\033[31mx\033[0m";
  if(!result || result->length!=(int64_t)strlen(expected) || memcmp(result->data,expected,(size_t)result->length))
   fail("direct C renderer and seventh _Bool argument");
  string_release((uintptr_t)result);
 }
 string_release((uintptr_t)format);
}
static void check_empty(void) {
 if(output_exec[ROOT_OFFSET/8]) fail("output left registered roots");
 for(int64_t kind=0;kind<=4;++kind) {
  struct output_stats stats=leak_stats(kind);
  if(stats.count || stats.bytes) { fprintf(stderr,"output leak kind=%lld count=%lld bytes=%lld\n",(long long)kind,(long long)stats.count,(long long)stats.bytes); fail("output leaked owned values"); }
 }
}
static size_t read_all(int fd,char *data,size_t size) {
 size_t used=0;
 for (;;) {
  ssize_t n=read(fd,data+used,size-used);
  if(n<0) fail("capture read");
  if(!n) return used;
  used+=(size_t)n;
  if(used==size) fail("capture capacity");
 }
}
int main(void) {
 signal(SIGPIPE,SIG_IGN);
 leak_enable();
 for(int64_t fd=-1;fd<=2;++fd) if(output_ansi(fd)!=(isatty((int)fd)!=0)) fail("C _Bool terminal query");
 const char *no_color[]={"NO_COLOR=1",NULL}; environment_set((uintptr_t)no_color);
 if(output_ansi(1) || output_ansi(2)) fail("NO_COLOR terminal query");
 environment_set(0); environment_shutdown(); check_empty();
 unsigned moving_start=0,mode_start=0,mode_end=18;
#ifdef OUTPUT_AES_DISABLED
 mode_start=15;mode_end=16;
#endif
#ifdef OUTPUT_BAD_ENTRY
 const unsigned provider_modes[]={0,0,0,0,4,6,7,8,9,10,11,12,13,14,17};
 if(OUTPUT_BAD_ENTRY<=0 || OUTPUT_BAD_ENTRY>=sizeof provider_modes/sizeof provider_modes[0]) fail("unknown provider control");
 moving_start=1; mode_start=provider_modes[OUTPUT_BAD_ENTRY]; mode_end=mode_start+1;
#elif defined(OUTPUT_RETURNING_EXIT)
 mode_start=4; mode_end=5;
#endif
 unsigned moving_end=2;
#ifdef OUTPUT_LLVM_CONTROL
 moving_end=1;
#endif
 for(unsigned moving=moving_start;moving<moving_end;++moving) for(unsigned mode=mode_start;mode<mode_end;++mode) {
  int out[2],err[2]; if(pipe(out) || pipe(err)) fail("capture pipes");
  pid_t child=fork(); if(child<0) fail("fork");
  if(!child) {
   close(out[0]); close(err[0]);
   if(dup2(out[1],1)<0 || dup2(err[1],2)<0) _Exit(90);
   close(out[1]); close(err[1]);
   if(moving) {
    capacity=65536; active=malloc(capacity); if(!active) fail("output stack");
    moving_top=(uintptr_t)active+capacity; limit=moving_top-1024;
    output_coro[0]=(uintptr_t)output_exec; output_current=(uintptr_t)output_coro;
    output_stack_bounds();
   }
   if(mode<2) { if(moving) run_output(mode ? 40 : 2); else RunOutput(mode ? 40 : 2); }
   else if(mode==2) { if(moving) run_values(); else OutputValues(); }
   else if(mode==3) { if(moving) run_stack_bytes(); else output_stack_bytes(); }
   else if(mode==4) { if(moving) run_exit(37); else OutputExit(37); fail("process exit returned"); }
   else if(mode==5) { if(moving) run_c_renderer(); else output_c_renderer(); }
   else if(mode==6) { if(moving) run_arguments(); else output_arguments(); }
   else if(mode==7) { if(moving) run_environment(); else output_environment(); }
   else if(mode==8) { if(moving) run_registry(); else output_registry(); }
   else if(mode==9) { if(moving) run_time(); else output_time(); }
   else if(mode==10) { if(moving) run_bytes(); else output_bytes(); }
   else if(mode==11) { if(moving) run_calendar(); else output_calendar(); }
   else if(mode==12) { if(moving) run_descriptor_gate(); else output_descriptor_gate(); }
   else if(mode==13) { if(moving) run_embedded(); else output_embedded(); }
   else if(mode==14) { if(moving) run_profile(); else output_profile(); }
   else if(mode==15) { if(moving) run_crypto(); else output_crypto(); }
   else if(mode==16) { if(moving) run_records(); else output_records(); }
   else { if(moving) run_channels(); else output_channels(); }
   limit=0; output_current=0;
   environment_shutdown();
   check_empty();
   if(moving && !migrations) fail("output did not exercise stack growth");
   free(active);
   _Exit(0);
  }
  close(out[1]); close(err[1]); int status;
  if(waitpid(child,&status,0)!=child) fail("wait");
  char actual[4096],errors[4096],expected[4096]; size_t length=read_all(out[0],actual,sizeof actual),error_length=read_all(err[0],errors,sizeof errors),wanted=0;
  close(out[0]); close(err[0]);
  if(mode<2) {
   unsigned depth=mode ? 40 : 2;
   for(unsigned n=depth;n;--n) wanted+=(size_t)snprintf(expected+wanted,sizeof expected-wanted,"level %u %u\n",n,n);
   memcpy(expected+wanted,"A\0B\n",4);wanted+=4;
   for(unsigned n=1;n<=depth;++n) wanted+=(size_t)snprintf(expected+wanted,sizeof expected-wanted,"done %u\n",n);
  } else if(mode==2) { const char *s="values true 18446744073709551615 0.100000\nlist [1, -2, 3]\n"; wanted=strlen(s);memcpy(expected,s,wanted); }
  else if(mode==3) { wanted=7;memcpy(expected,"C\0path\n",wanted); }
  else if(mode==4) { wanted=8;memcpy(expected,"exit 37\n",wanted); }
  unsigned exit_code=mode==4 ? 37 : 0;
  bool good_status=WIFEXITED(status) && WEXITSTATUS(status)==exit_code;
  size_t wanted_error=mode<2 ? 3u : 0u;
#if defined(OUTPUT_BAD_ENTRY) || defined(OUTPUT_RETURNING_EXIT)
  good_status=WIFSIGNALED(status) && WTERMSIG(status)==SIGILL;
  wanted_error=0;
#ifdef OUTPUT_BAD_ENTRY
  if(OUTPUT_BAD_ENTRY!=4) wanted=0;
#endif
#endif
  if(!good_status || length!=wanted || memcmp(actual,expected,wanted) || error_length!=wanted_error || (wanted_error && memcmp(errors,"ERR",3))) {
   fprintf(stderr,"output mode=%u moving=%u status=%x bytes=%zu/%zu stderr=%zu\n",mode,moving,status,length,wanted,error_length);
   fwrite(actual,1,length,stderr);fwrite(errors,1,error_length,stderr);
   fail("production output, exit or lifetime");
  }
 }
#if !defined(OUTPUT_BAD_ENTRY) && !defined(OUTPUT_RETURNING_EXIT)
 output_fault_cases();
 output_oom_cases();
#endif
 puts("production output: literals, renderer, C stack bytes, ownership, exit and moving stacks pass");
 return 0;
}

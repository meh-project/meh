#ifdef OWNED_SOURCE_DIAGNOSTICS
static void owned_diagnostic_bounds(void) {
 owned_exec[OWNED_STACK_STACK/8]=(uintptr_t)active;
 owned_exec[OWNED_STACK_RESERVATION/8]=capacity;
 owned_exec[OWNED_STACK_COMMITTED/8]=(uintptr_t)active;
 *(uint32_t *)((uintptr_t)owned_exec+OWNED_STACK_ARENA)=1;
 owned_exec[OWNED_STACK_USABLE/8]=capacity;
}
#ifdef OWNED_DIAGNOSTIC_KIND
extern void source_nil(uint64_t,int64_t) __asm__("mehfn.nilDeref");
extern void source_divzero(uint64_t,int64_t) __asm__("mehfn.divZero");
extern void run_source_diagnostic(void);
void source_stack_path(void) {
 // The caller frame is copied before the provider consumes this path. Force
 // its frame link to remain visible to the ordinary frame-chain relocation.
 void *volatile frame=__builtin_frame_address(0); (void)frame;
#ifdef OWNED_DIAGNOSTIC_SCALAR
#ifdef OWNED_DIAGNOSTIC_SCALAR_POSITIVE
 if(scalar_diagnostic(4,2)!=12 || !migrations || owned_exec[OWNED_ROOT_OFFSET/8])
  fail("scalar frame arguments, growth or cleanup");
 fputs("scalar arguments survive stack growth\n",stderr);
 _Exit(0);
#else
 (void)scalar_diagnostic(4,0);
#endif
#else
 char path[]="caller-frame.meh";
 if(OWNED_DIAGNOSTIC_KIND) source_nil((uintptr_t)path,73);
 else source_divzero((uintptr_t)path,73);
#endif
 fail("source diagnostic returned to C");
}
static void source_diagnostic_control(void) {
 memset(owned_exec,0,sizeof owned_exec);
 memset(owned_coro,0,sizeof owned_coro);
 owned_coro[0]=(uintptr_t)owned_exec; owned_current=NULL;
#ifdef OWNED_DIAGNOSTIC_MOVING
 owned_current=owned_coro;
 capacity=65536; active=malloc(capacity);
 if(!active) fail("diagnostic stack allocation");
 moving_top=(uintptr_t)active+capacity; limit=moving_top-1024;
 owned_diagnostic_bounds();
#endif
#ifdef OWNED_DIAGNOSTIC_C_PATH
#ifdef OWNED_DIAGNOSTIC_MOVING
 run_source_diagnostic();
#else
 source_stack_path();
#endif
#else
#ifdef OWNED_DIAGNOSTIC_MOVING
 (void)run_owned(4,0,27+OWNED_DIAGNOSTIC_KIND,0);
#else
 (void)RunOwned(4,0,27+OWNED_DIAGNOSTIC_KIND,0);
#endif
#endif
 fail("source diagnostic returned");
}
#else
void source_stack_path(void) { fail("unexpected diagnostic probe"); }
#endif
#endif

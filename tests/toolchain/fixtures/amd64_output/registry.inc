extern int64_t RegistryChange(int64_t,uint64_t,int64_t,int64_t,int64_t) __asm__(OUTPUT_PREFIX "RegistryChange");
extern void registry_register(uint64_t,int64_t,int64_t) __asm__("mehfn.leakRegister");
extern void registry_resize(uint64_t,int64_t) __asm__("mehfn.leakResize");
extern void registry_unregister(uint64_t) __asm__("mehfn.leakUnregister");
static void registry_expect(int64_t kind,int64_t count,int64_t bytes) {
 struct output_stats value=leak_stats(kind);
 if(value.count!=count || value.bytes!=bytes) fail("registry count or signed byte size");
}
static __attribute__((noinline)) void registry_direct(unsigned operation,uint64_t key,int64_t kind,int64_t size) {
 void *volatile frame=__builtin_frame_address(0); (void)frame;
 unsigned before=migrations;
 if(limit) limit=(uintptr_t)__builtin_frame_address(0);
 if(operation==0) registry_register(key,kind,size);
 else if(operation==1) registry_resize(key,size);
 else registry_unregister(key);
 if(limit && migrations==before) fail("registry entry did not grow its stack");
}
void output_registry(void) {
 /* The odd key cannot name a managed header, but deliberately resembles a
    frame address during migration. Diagnostic identities must stay unchanged. */
 uint64_t key=limit ? moving_top-7 : UINT64_MAX-30;
 int64_t kind=INT64_MIN+17,other=-17,size=limit ? (int64_t)(moving_top-23) : INT64_MAX-31;
 registry_expect(kind,0,0);registry_expect(other,0,0);
 if(RegistryChange(40,0,kind,33,0)) fail("recursive null registry key");
 registry_expect(kind,0,0);
 registry_direct(1,key,kind,27);registry_expect(kind,0,0);
 if(RegistryChange(40,key,kind,size,0)) fail("recursive registry register");
 registry_expect(kind,1,size);
 if(RegistryChange(40,key,kind,-257,1)) fail("recursive registry resize");
 registry_expect(kind,1,-257);
 registry_direct(0,key,other,19);
 registry_expect(other,1,19);registry_expect(kind,1,-257);
 registry_direct(1,key,other,31);
 registry_expect(other,1,31);registry_expect(kind,1,-257);
 if(RegistryChange(40,key,other,0,2)) fail("recursive registry unregister");
 registry_expect(other,0,0);registry_expect(kind,1,-257);
 registry_direct(2,key,kind,0);registry_expect(kind,0,0);
 registry_direct(2,key,kind,0);registry_expect(kind,0,0);
}

// The harness prefixes the generated public header and expected ABI values.
#include <stdio.h>
extern int64_t runtime_abi(void) __asm__("mehfn.MehRuntimeABI");
extern void runtime_start(void) __asm__("mehfn.runtimeStartup");
extern uint64_t map_new(int64_t,int64_t,int64_t,uint64_t,uint64_t) __asm__("mehfn.mapNew");
extern void map_set(uint64_t,uintptr_t,uintptr_t) __asm__("mehfn.mapSet");
extern int64_t map_get(uint64_t,uintptr_t,uintptr_t) __asm__("mehfn.mapGet");
extern bool map_equal(uint64_t,uintptr_t,uintptr_t) __asm__("mehfn.mapKeysEqual");
extern void map_release(uint64_t) __asm__("mehfn.mapRelease");
extern uint64_t str_new(uintptr_t,int64_t) __asm__("mehfn.strNew");
extern int32_t str_compare(uint64_t,uint64_t) __asm__("mehfn.strCmp");
extern void str_release(uint64_t) __asm__("mehfn.strRelease");
#ifdef EXPECT_SOURCE_PROBE
extern int64_t source_probe(void) __asm__("mehfn.NativeArchiveProbe");
#endif
int main(void) {
#ifdef EXPECT_SOURCE_PROBE
 if(source_probe()!=7) return 5;
#endif
 if(meh_runtime_mehCompilerABI()!=EXPECTED_COMPILER_ABI || meh_runtime_mehRuntimeDiagnostics()!=EXPECTED_DIAGNOSTICS || runtime_abi()!=EXPECTED_RUNTIME_ABI) return 1;
 runtime_start();
 uint64_t m=map_new(8,8,0,0,0),key=7,other=9,value=UINT64_C(0x8123456789abcdef),out=0;
 if(!m || !map_equal(m,(uintptr_t)&key,(uintptr_t)&key) || map_equal(m,(uintptr_t)&key,(uintptr_t)&other)) return 2;
 map_set(m,(uintptr_t)&key,(uintptr_t)&value);
 if(map_get(m,(uintptr_t)&key,(uintptr_t)&out)!=1 || out!=value || map_get(m,(uintptr_t)&other,(uintptr_t)&out)!=0) return 3;
 map_release(m);
 uint64_t a=str_new((uintptr_t)"alpha",5),b=str_new((uintptr_t)"beta",4);
 if(str_compare(a,b)!=-1 || str_compare(b,a)!=1 || str_compare(a,a)!=0) return 4;
 str_release(a); str_release(b);
 puts("fresh native runtime archive: C aliases, startup, TLS, allocation, maps, booleans and signed string results pass");
 return 0;
}

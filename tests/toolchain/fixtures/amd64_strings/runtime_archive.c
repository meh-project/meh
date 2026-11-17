// The harness prefixes the generated public header and expected ABI values.
#include <stdio.h>
#include <string.h>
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
extern uint64_t str_append(uint64_t,uint64_t) __asm__("mehfn.strAppend");
extern uint64_t str_prepend(uint64_t,uint64_t) __asm__("mehfn.strPrepend");
extern void str_retain(uint64_t) __asm__("mehfn.strRetain");
extern void leak_enable(void) __asm__("mehfn.leakEnable");
extern void leak_resize(uint64_t,int64_t) __asm__("mehfn.leakResize");
struct leak_stats { int64_t count,bytes; };
extern struct leak_stats leak_stats(int64_t) __asm__("mehfn.leakKindStats");
static int64_t fresh_string_size(uint64_t address) {
 meh_str *s=(void *)(uintptr_t)address; uintptr_t base;
 memcpy(&base,s->data-8,8);
 return 32+(int64_t)((uintptr_t)s->data-base)+(int64_t)s->capacity;
}
static bool check_stats(int64_t count,int64_t bytes) {
 struct leak_stats actual=leak_stats(0);
 if(actual.count==count && actual.bytes==bytes) return true;
 fprintf(stderr,"string registry: %lld/%lld objects, %lld/%lld bytes\n",
  (long long)actual.count,(long long)count,(long long)actual.bytes,(long long)bytes);
 return false;
}
static bool check_string_tracking(void) {
 uint64_t untracked=str_new((uintptr_t)"before",6);
 leak_enable(); leak_resize(untracked,fresh_string_size(untracked));
 if(!check_stats(0,0)) return false;
 str_release(untracked);
 uint64_t a=str_new((uintptr_t)"one",3),b=str_new((uintptr_t)"two",3);
 int64_t ab=fresh_string_size(a)+fresh_string_size(b);
 if(!check_stats(2,ab)) return false;
 str_retain(a); uint64_t value=str_append(a,b);
 int64_t vb=fresh_string_size(value);
 if(!check_stats(3,ab+vb)) return false;
 value=str_append(value,b); vb=fresh_string_size(value);
 if(!check_stats(3,ab+vb)) return false;
 value=str_prepend(value,b);
 if(!check_stats(3,ab+vb)) return false;
 uint64_t prefix=str_new((uintptr_t)"0123456789abcdef0123456789abcdef",32);
 int64_t pb=fresh_string_size(prefix);
 leak_resize(a,fresh_string_size(a)+1);
 if(!check_stats(4,ab+vb+pb+1)) return false;
 leak_resize(a,fresh_string_size(a));
 value=str_prepend(value,prefix); vb=fresh_string_size(value);
 if(!check_stats(4,ab+vb+pb)) return false;
 meh_str *original=(void *)(uintptr_t)a,*result=(void *)(uintptr_t)value;
 if(original->length!=3 || memcmp(original->data,"one",3) || result->length!=44 ||
    memcmp(result->data,"0123456789abcdef0123456789abcdeftwoonetwotwo",44)) return false;
 str_release(value); str_release(prefix); str_release(a); str_release(b);
 return check_stats(0,0);
}
extern uint64_t numeric_int(int64_t) __asm__("mehfn.fmtIntString");
extern uint64_t numeric_uint(uint64_t) __asm__("mehfn.fmtUintString");
extern uint64_t numeric_float(double) __asm__("mehfn.fmtFloatString");
static bool numeric_text(uint64_t value,const char *expected) {
 meh_str *text=(void *)(uintptr_t)value;
 bool matches=text && text->length==strlen(expected) && !memcmp(text->data,expected,text->length);
 str_release(value);
 for(int64_t kind=0;kind<=4;++kind) { struct leak_stats stats=leak_stats(kind); if(stats.count || stats.bytes) return false; }
 return matches;
}
static bool check_numeric_entries(void) {
 uintptr_t entries[]={(uintptr_t)numeric_int,(uintptr_t)numeric_uint,(uintptr_t)numeric_float};
 for(size_t i=0;i<sizeof entries/sizeof entries[0];++i) {
  uint64_t tag;memcpy(&tag,(void *)entries[i],8);
  if(tag!=UINT64_C(0x3148454d00841f0f)) { fprintf(stderr,"missing checked numeric entry %zu\n",i);return false; }
 }
 struct {int64_t value;const char *text;} signed_cases[]={ {0,"0"},{INT64_MIN,"-9223372036854775808"},{INT64_MAX,"9223372036854775807"} };
 struct {uint64_t value;const char *text;} unsigned_cases[]={ {0,"0"},{UINT64_MAX,"18446744073709551615"} };
 struct {double value;const char *text;} real_cases[]={ {0,"0"},{-0.0,"-0"},{0.1,"0.1"},{1.25,"1.25"},{-1.25,"-1.25"},{1e20,"1e+20"},{0x1p-1074,"4.94066e-324"},{-0x1p-1074,"-4.94066e-324"},{0x1p-1022,"2.22507e-308"} };
 for(size_t i=0;i<sizeof signed_cases/sizeof signed_cases[0];++i) if(!numeric_text(numeric_int(signed_cases[i].value),signed_cases[i].text)) return false;
 for(size_t i=0;i<sizeof unsigned_cases/sizeof unsigned_cases[0];++i) if(!numeric_text(numeric_uint(unsigned_cases[i].value),unsigned_cases[i].text)) return false;
 for(size_t i=0;i<sizeof real_cases/sizeof real_cases[0];++i) if(!numeric_text(numeric_float(real_cases[i].value),real_cases[i].text)) return false;
 return true;
}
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
 if(!check_string_tracking()) return 6;
 if(!check_numeric_entries()) return 7;
 puts("fresh native runtime archive: C aliases, startup, TLS, allocation, maps, booleans and signed string results pass");
 return 0;
}

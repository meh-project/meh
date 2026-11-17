#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
struct text { int32_t refs; const char *data; int64_t capacity,length; };
struct shape_pair { struct text *value,*error; };
struct leak_pair { int64_t count,bytes; };
extern struct text *str_new(uint64_t,int64_t) __asm__("mehfn.strNew");
extern void str_retain(uint64_t) __asm__("mehfn.strRetain");
extern void str_release(uint64_t) __asm__("mehfn.strRelease");
extern void leak_enable(void) __asm__("mehfn.leakEnable");
extern struct leak_pair leak_stats(int64_t) __asm__("mehfn.leakKindStats");
extern void env_shutdown(void) __asm__("mehfn.runtimeEnvShutdown");
extern struct shape_pair ShapeProbe(struct text *) __asm__("shape.ShapeProbe");
static int equal(struct text *value,const char *expected) {
 return value && value->length==(int64_t)strlen(expected) && !memcmp(value->data,expected,(size_t)value->length);
}
int main(void) {
 const struct {const char *input,*expected;} cases[]={
  {"fn main(){println(\"hi\")}","fn main()\n{\n\tprintln(\"hi\")\n}\n"},
  {"class Example { value:int64 fn init() {} fn clear() {} }","class Example\n{\n\tvalue:int64\n\n\tfn init()\n\t{\n\t}\n\n\tfn clear()\n\t{\n\t}\n}\n"},
  {"x = a+b\n","x = a + b\n"},
  {"fn broken(",NULL}
 };
 leak_enable();
 for(unsigned i=0;i<sizeof cases/sizeof cases[0];++i) {
  struct shape_pair out=ShapeProbe(str_new((uintptr_t)cases[i].input,(int64_t)strlen(cases[i].input)));
  if(cases[i].expected) {
   if(out.error || !equal(out.value,cases[i].expected)) { fprintf(stderr,"shape output case=%u\n",i);return 1; }
   str_retain((uintptr_t)out.value);
   struct shape_pair again=ShapeProbe(out.value);
   if(again.error || !equal(again.value,cases[i].expected)) { fprintf(stderr,"shape idempotence case=%u\n",i);return 2; }
   str_release((uintptr_t)again.value);str_release((uintptr_t)again.error);
  } else if(!out.error || out.error->length<=0 || (out.value && out.value->length)) return 3;
  str_release((uintptr_t)out.value);str_release((uintptr_t)out.error);
 }
 env_shutdown();
 for(int64_t kind=0;kind<5;++kind) {
  struct leak_pair stats=leak_stats(kind);
  if(stats.count || stats.bytes) { fprintf(stderr,"shape leak kind=%lld count=%lld\n",(long long)kind,(long long)stats.count);return 4; }
 }
 puts("native syntax.Shape: formatting, method spacing, idempotence, errors and ownership pass");
 return 0;
}

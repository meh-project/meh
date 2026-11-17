extern int64_t RunEnvironment(int64_t) __asm__(OUTPUT_PREFIX "RunEnvironment");
extern void env_get(uint64_t,struct output_string *) __asm__("mehfn.envGetInto");
extern void env_set(uint64_t,struct output_string *,struct output_string *) __asm__("mehfn.runtimeEnvSetInto");
extern void env_unset(uint64_t,struct output_string *) __asm__("mehfn.runtimeEnvUnsetInto");
extern void env_pair(uint64_t,struct output_string *,bool) __asm__("mehfn.envPairInto");
static struct output_string *environment_text(const char *text) {
 return string_new((uintptr_t)text,(int64_t)strlen(text));
}
static __attribute__((noinline)) void environment_c_call(unsigned operation,const char *expected,bool flag) {
 void *volatile frame=__builtin_frame_address(0); (void)frame;
 volatile struct {struct output_string *value;uint64_t flag;} result={NULL,UINT64_MAX};
 struct output_string *key=NULL,*text=NULL;
 if(operation==0) text=environment_text(expected);
 else { key=environment_text("DIRECT"); if(operation==2) text=environment_text("c=µ"); }
 unsigned before=migrations;
 if(limit) limit=(uintptr_t)__builtin_frame_address(0);
 if(operation==0) env_pair((uintptr_t)&result,text,flag);
 else if(operation==1) env_get((uintptr_t)&result,key);
 else if(operation==2) env_set((uintptr_t)&result,key,text);
 else env_unset((uintptr_t)&result,key);
 if(limit && migrations==before) fail("C environment output did not grow its stack");
 process_text(result.value,expected);
 if(result.flag!=(uint64_t)flag) fail("C environment flag is not a canonical word");
 if(!result.value || (result.value->refs!=1 && result.value->refs!=INT32_MAX)) fail("C environment string ownership");
 string_release((uintptr_t)result.value);
}
void output_environment(void) {
 /* Only the output address moves. envp and its byte strings outlive stacks. */
 static const char *initial[]={"BASE=v=µ","EMPTY=","ODD","PATH=/native path",NULL};
 environment_set((uintptr_t)initial);
 int64_t result=RunEnvironment(40);
 if(result) { fprintf(stderr,"environment result=%lld\n",(long long)result); fail("recursive environment semantics"); }
 environment_c_call(0,"c payload",false);
 environment_c_call(0,"c payload",true);
 environment_c_call(1,"",false);
 environment_c_call(2,"",false);
 environment_c_call(1,"c=µ",true);
 environment_c_call(3,"",false);
 environment_c_call(1,"",false);
 environment_set(0);
}

extern void process_set_args(int64_t,uint64_t) __asm__("mehfn.runtimeSetArgs");
extern struct output_string *process_name(void) __asm__("mehfn.Progname");
extern struct output_string *ProcessName(int64_t,bool) __asm__(OUTPUT_PREFIX "ProcessName");
struct process_args { int32_t refs; int64_t length,capacity; struct output_string **items; };
extern struct process_args *ProcessArgs(int64_t) __asm__(OUTPUT_PREFIX "ProcessArgs");
extern void ProcessDrop(struct process_args *) __asm__(OUTPUT_PREFIX "ProcessDrop");
static void process_text(struct output_string *value,const char *expected) {
 if(!value || value->length!=(int64_t)strlen(expected) || memcmp(value->data,expected,(size_t)value->length)) fail("process argument bytes");
}
void output_arguments(void) {
 /* The OS argument snapshot outlives every movable stack. */
 static const char *args[]={"/tmp/programme with spaces","","two words","\xc3\xa5",NULL};
 for(int64_t count=-1;count<=4;++count) {
  process_set_args(count,count!=0 ? (uintptr_t)args : 0);
  const char *expected=count>0 ? args[0] : "";
  for(unsigned qualified=0;qualified<2;++qualified) {
   struct output_string *name=ProcessName(20,(bool)qualified);
   process_text(name,expected);
   string_release((uintptr_t)name);
  }
  unsigned before=migrations;
  if(limit) limit=(uintptr_t)__builtin_frame_address(0);
  struct output_string *direct=process_name();
  if(limit && migrations==before) fail("direct C process getter did not grow its stack");
  process_text(direct,expected);string_release((uintptr_t)direct);
  struct process_args *first=ProcessArgs(20),*second=ProcessArgs(0);
  process_set_args(0,0);
  int64_t wanted=count>0 ? count-1 : 0;
  if(!first || !second || first==second || first->refs!=1 || second->refs!=1 || first->length!=wanted || second->length!=wanted) fail("argv independent owned snapshots");
  for(int64_t i=0;i<wanted;++i) {
   process_text(first->items[i],args[i+1]);process_text(second->items[i],args[i+1]);
   if(first->items[i]==second->items[i]) fail("argv string snapshots share storage");
  }
  ProcessDrop(first);ProcessDrop(second);
 }
 process_set_args(0,0);
}

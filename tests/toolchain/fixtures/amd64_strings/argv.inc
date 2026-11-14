extern void NativeSetArgs(int64_t,uintptr_t) __asm__("strings.NativeSetArgs");
extern int64_t ArgCount(void) __asm__("strings.ArgCount");
extern int64_t ArgShadow(void) __asm__("strings.ArgShadow");
extern uint64_t ArgSnapshot(void) __asm__("strings.ArgSnapshot");
extern struct text *ArgAt(int64_t) __asm__("strings.ArgAt");
extern struct scalar_list *ArgValues(void) __asm__("strings.ArgValues");
extern void ArgDrop(struct scalar_list *) __asm__("strings.ArgDrop");
extern void ArgDiscard(void) __asm__("strings.ArgDiscard");
/* Namespace-only tail bridge: exercise the production provider body. */
__asm__(".text\n.globl mehfn.runtimeStartupArgv\nmehfn.runtimeStartupArgv:\njmp strings.NativeStartupArgv\n");
void leakRegister(uint64_t address,int64_t kind,int64_t size) {
 unsigned index=index_of(address);
 struct text *value=(void *)(uintptr_t)address;
 if(kind!=0 || sizes[index]!=sizeof *value || value_kind[index] || value->refs!=1 ||
    value->capacity<1 || size!=56+(int64_t)value->capacity)
  fail("production argv string registration ABI");
 value_kind[index]=1;
 CLOBBER();
}
void ArgvBytesMove(uintptr_t destination,uintptr_t source,int64_t count) {
 if(count<0) fail("argv byte count");
 if(count) memmove((void *)destination,(void *)source,(size_t)count);
 CLOBBER();
}
static void argv_controls(void) {
 const char *args[]={"programme","","two words","\xc3\xa5",NULL};
 for(unsigned n=0;n<5;++n) {
  NativeSetArgs(n,(uintptr_t)args);
  int64_t wanted=n ? (int64_t)n-1 : 0;
  if(ArgCount()!=wanted || ArgShadow()!=2) fail("argv count or local/parameter shadow");
  ArgDiscard();
  struct scalar_list *values=ArgValues();
  if(!values || values->refs!=1 || values->length!=wanted) fail("argv result ownership/layout");
  for(int64_t i=0;i<wanted;++i) {
   struct text *value=ArgAt(i);
   check_text(value,args[i+1]); str_release((uintptr_t)value);
   check_text((struct text *)(uintptr_t)values->items[i],args[i+1]);
  }
  ArgDrop(values);
  if(n==4 && ArgSnapshot()) fail("argv independent snapshots");
 }
 NativeSetArgs(0,0);
}

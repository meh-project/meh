struct managed_callable { uintptr_t data, table; };
struct managed_table { void (*drop)(uintptr_t); void *invoke; const void *descriptor; };
extern int64_t ManagedCallbacks(int64_t) __asm__("strings.ManagedCallbacks");
extern struct text *ManagedInvoke(struct managed_callable,struct text *) __asm__("strings.ManagedInvoke");
extern int64_t ManagedBorrow(struct managed_callable,struct text *) __asm__("strings.ManagedBorrow");
extern double ManagedTemporary(struct managed_callable) __asm__("strings.ManagedTemporary");
extern struct text *ManagedStack(struct managed_callable,struct text *) __asm__("strings.ManagedStack");
struct managed_box { int32_t refs; struct text *text; };
extern int64_t ManagedClassBorrow(struct managed_callable,struct managed_box *) __asm__("strings.ManagedClassBorrow");
extern int64_t ManagedClassTake(struct managed_callable,struct managed_box *) __asm__("strings.ManagedClassTake");
extern int64_t ManagedFunctionAuto(struct managed_callable,struct managed_callable) __asm__("strings.ManagedFunctionAuto");
extern int64_t ManagedFunctionManual(struct managed_callable,struct managed_callable) __asm__("strings.ManagedFunctionManual");
int64_t CtorMarker(void) {
	CLOBBER();
	__asm__ volatile("xor %%edx,%%edx" ::: "rdx","cc");
	return 31;
}
static void managed_drop(uintptr_t address) { fail("borrowed callable was destroyed"); (void)address; }
static void managed_consume(uintptr_t env) {
	if (*(int32_t *)env!=2) fail("managed invoke receiver hold");
	release(env,managed_drop);
	CLOBBER();
}
static struct text *managed_owned(uintptr_t env,struct text *value) {
	if (value->refs!=2) fail("owned callback argument hold");
	managed_consume(env);
	return value;
}
static int64_t managed_borrowed(uintptr_t env,struct text *value) {
	if (value->refs!=2) fail("borrowed callback argument hold");
	int64_t length=value->length;
	managed_consume(env);
	return length;
}
static double managed_temporary(uintptr_t env,struct text *value) {
	if (value->refs!=1 || value->length!=9 || memcmp(value->data,"temporary",9))
		fail("borrowed temporary callback argument");
	managed_consume(env);
	return 9.25;
}
static int64_t managed_reentrant(uintptr_t env,struct text *value) {
	if (value->refs!=2) fail("missing borrowed callback hold before owner replacement");
	str_release((uintptr_t)value);
	if (value->refs!=1 || value->length!=5 || memcmp(value->data,"alias",5))
		fail("borrowed argument must survive owner replacement");
	managed_consume(env);
	return 5;
}
static struct text *managed_stacked(uintptr_t env,int64_t a,int64_t b,int64_t c,int64_t d,int64_t e,struct text *value) {
	if (a!=1 || b!=2 || c!=3 || d!=4 || e!=5) fail("managed callback stack argument ABI");
	return managed_owned(env,value);
}
static int64_t managed_class_borrowed(uintptr_t env,struct managed_box *value) {
	if (value->refs!=2 || value->text->refs!=1) fail("ordinary callback class borrow hold");
	int64_t length=value->text->length;
	managed_consume(env);
	return length;
}
static int64_t managed_class_taken(uintptr_t env,struct managed_box *value) {
	if (value->refs!=1 || value->text->refs!=1) fail("taking callback class ownership");
	int64_t length=value->text->length;
	managed_consume(env);
	str_release((uintptr_t)value->text); raw_free((uintptr_t)value);
	return length;
}
static int64_t managed_function_borrowed(uintptr_t env,struct managed_callable value) {
	int64_t refs=*(int32_t *)value.data;
	managed_consume(env);
	return refs;
}
static int64_t managed_scalar(uintptr_t env,int64_t value) { managed_consume(env); return value+1; }
static void managed_callback_controls(void) {
	for (int64_t i=0; i<19; ++i) {
		int64_t result=ManagedCallbacks(i);
		if (result!=42) {
			fprintf(stderr,"managed callback case %lld returned %lld\n",(long long)i,(long long)result);
			fail("managed callback reference or lifetime");
		}
	}
	uintptr_t env=class_alloc(8);
	struct managed_table table={managed_drop,managed_owned,NULL};
	struct managed_callable callback={env,(uintptr_t)&table};
	struct text *value=(void *)make((const unsigned char *)"owned",5,NULL,0);
	if (ManagedInvoke(callback,value)!=value || value->refs!=1) fail("managed owned callback result");
	str_release((uintptr_t)value);
	value=(void *)make((const unsigned char *)"borrowed",8,NULL,0);
	table.invoke=managed_borrowed;
	if (ManagedBorrow(callback,value)!=8 || value->refs!=1) fail("managed borrowed callback ABI");
	str_release((uintptr_t)value);
	table.invoke=managed_temporary;
	if (ManagedTemporary(callback)!=9.25) fail("FP result across temporary cleanup");
	table.invoke=managed_reentrant;
	value=(void *)make((const unsigned char *)"alias",5,NULL,0);
	unsigned alias=index_of((uintptr_t)value);
	if (ManagedBorrow(callback,value)!=5 || live[alias]) fail("borrowed callback hold cleanup");
	table.invoke=managed_stacked;
	value=(void *)make((const unsigned char *)"stack",5,NULL,0);
	if (ManagedStack(callback,value)!=value || value->refs!=1) fail("managed stack callback result");
	str_release((uintptr_t)value);
	struct managed_box *box=(void *)class_alloc(sizeof *box);
	box->text=(void *)make((const unsigned char *)"class",5,NULL,0);
	table.invoke=managed_class_borrowed;
	if (ManagedClassBorrow(callback,box)!=5 || box->refs!=1) fail("managed class borrow ABI");
	table.invoke=managed_class_taken;
	if (ManagedClassTake(callback,box)!=5) fail("managed class take ABI");
	struct managed_table argument_table={managed_drop,managed_scalar,NULL};
	struct managed_callable argument={class_alloc(8),(uintptr_t)&argument_table};
	table.invoke=managed_function_borrowed;
	if (ManagedFunctionAuto(callback,argument)!=2 || ManagedFunctionManual(callback,argument)!=1 || *(int32_t *)argument.data!=1)
		fail("automatic/manual borrowed callable holds");
	raw_free(argument.data);
	if (*(int32_t *)env!=1) fail("unbalanced managed callback receiver hold");
	raw_free(env);
}

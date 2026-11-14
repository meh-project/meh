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
static void managed_multi_controls(struct managed_callable);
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
	managed_multi_controls(callback);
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
struct managed_multi_result {
	struct text *text;
	uintptr_t error;
	int64_t code;
};
struct managed_multi_class_result {
	int64_t code;
	struct text *text;
	struct managed_box *value;
};
extern struct managed_multi_result
ManagedMulti(struct managed_callable,
			 struct text *) __asm__("strings.ManagedMulti");
extern struct managed_multi_result
ManagedMultiOwned(struct managed_callable,
				  struct text *) __asm__("strings.ManagedMultiOwned");
extern struct managed_multi_result ManagedMultiStackControl(
	struct managed_callable,
	struct text *) __asm__("strings.ManagedMultiStackControl");
extern struct managed_multi_result
ManagedMultiStack(int64_t, int64_t, int64_t, int64_t, struct managed_callable,
				  struct text *) __asm__("strings.ManagedMultiStack");
extern struct managed_multi_class_result
ManagedMultiClass(struct managed_callable,
				  struct managed_box *) __asm__("strings.ManagedMultiClass");
struct managed_multi_mixed {
	double number;
	int64_t code;
};
struct managed_multi_numbers {
	int64_t first, second;
};
extern struct managed_multi_mixed
ManagedMultiMixed(struct managed_callable,
				  struct text *) __asm__("strings.ManagedMultiMixed");
extern struct managed_multi_numbers
ManagedMultiNumbers(struct managed_callable,
					struct text *) __asm__("strings.ManagedMultiNumbers");
static unsigned managed_multi_deaths;
static unsigned managed_multi_argument_refs;
static struct text *managed_multi_owned(uintptr_t env, struct text *value) {
	if (value->refs != (int32_t)managed_multi_argument_refs)
		fail("multiple-result callback argument holds");
	managed_consume(env);
	return value;
}
static void managed_multi_drop(uintptr_t value) {
	++managed_multi_deaths;
	raw_free(value);
}
#ifndef LLVM_PRIVATE_ABI
static void managed_multi_result(struct managed_multi_result result,
								 struct text *value, int64_t code) {
	if (result.text != value || result.error || result.code != code ||
		value->refs != 1)
		fail("callable host multiple results");
	str_release((uintptr_t)result.text);
}
#endif
extern int64_t ManagedMultiCheck(struct managed_callable, struct text *,
								 int64_t) __asm__("strings.ManagedMultiCheck");
extern int64_t
ManagedMultiOwnedCheck(struct managed_callable,
					   struct text *) __asm__("strings.ManagedMultiOwnedCheck");
extern int64_t ManagedMultiClassCheck(
	struct managed_callable,
	struct managed_box *) __asm__("strings.ManagedMultiClassCheck");
extern int64_t ManagedMultiBorrowCheck(struct text *) __asm__(
	"strings.ManagedMultiBorrowCheck");
static void managed_multi_controls(struct managed_callable callback) {
	struct managed_table table = {managed_drop, managed_multi_owned, NULL};
	callback.table = (uintptr_t)&table;
#ifndef LLVM_PRIVATE_ABI
	{
		struct managed_multi_result (*cases[])(struct managed_callable,
											   struct text *) = {
			ManagedMulti, ManagedMultiStackControl};
		for (unsigned i = 0; i < 2; ++i) {
			struct text *value =
				(void *)make((const unsigned char *)"tuple", 5, NULL, 0);
			managed_multi_argument_refs = i ? 3 : 2;
			managed_multi_result(cases[i](callback, value), value, i ? 15 : 5);
		}
		/* The native public boundary uses SysV pair rollback. The private LLVM
					aggregate convention is checked through
		   ManagedMultiStackControl above. */
		struct text *stack =
			(void *)make((const unsigned char *)"stack", 5, NULL, 0);
		managed_multi_argument_refs = 3;
		managed_multi_result(ManagedMultiStack(1, 2, 3, 4, callback, stack),
							 stack, 15);
		unsigned deaths = managed_multi_deaths;
		uintptr_t owned = class_alloc(8);
		unsigned allocation = index_of(owned);
		struct managed_table owned_table = {managed_multi_drop,
											managed_multi_owned, NULL};
		struct managed_callable owned_callback = {owned,
												  (uintptr_t)&owned_table};
		struct text *value =
			(void *)make((const unsigned char *)"owned", 5, NULL, 0);
		managed_multi_argument_refs = 2;
		managed_multi_result(ManagedMultiOwned(owned_callback, value), value,
							 5);
		if (live[allocation] || managed_multi_deaths != deaths + 1)
			fail("owned callable cleanup across multiple results");
		struct managed_box *box = (void *)class_alloc(sizeof *box);
		box->text = (void *)make((const unsigned char *)"class", 5, NULL, 0);
		struct managed_table class_table = {managed_drop,
											managed_class_borrowed, NULL};
		struct managed_callable class_callback = {callback.data,
												  (uintptr_t)&class_table};
		struct managed_multi_class_result result =
			ManagedMultiClass(class_callback, box);
		if (result.code != 5 || result.value != box || box->refs != 2 ||
			!result.text || result.text->length != 5 ||
			memcmp(result.text->data, "multi", 5))
			fail("borrowed class across callable host results");
		str_release((uintptr_t)result.text);
		release((uintptr_t)box, managed_drop);
		if (box->refs != 1 || *(int32_t *)callback.data != 1)
			fail("multiple result caller holds");
		str_release((uintptr_t)box->text);
		raw_free((uintptr_t)box);
		managed_multi_argument_refs = 2;
		value = (void *)make((const unsigned char *)"mixed", 5, NULL, 0);
		unsigned mixed_allocation = index_of((uintptr_t)value);
		struct managed_multi_mixed mixed = ManagedMultiMixed(callback, value);
		if (mixed.number != 5.25 || mixed.code != 5 || live[mixed_allocation])
			fail("mixed callable host C result registers");
		value = (void *)make((const unsigned char *)"words", 5, NULL, 0);
		unsigned words = index_of((uintptr_t)value);
		struct managed_multi_numbers numbers =
			ManagedMultiNumbers(callback, value);
		if (numbers.first != 5 || numbers.second != -7 || live[words])
			fail("integer callable host C result registers");
	}
#endif
	/* Source callers exercise LLVM's private tuple convention as well as the
				native private path, with the same value, alias and lifetime
	   assertions. */
	for (unsigned i = 0; i < 5; ++i) {
		struct text *value =
			(void *)make((const unsigned char *)"tuple", 5, NULL, 0);
		unsigned allocation = index_of((uintptr_t)value);
		managed_multi_argument_refs = (i == 1 || i == 2) ? 4 : 3;
		if (ManagedMultiCheck(callback, value, i) != 42 || live[allocation])
			fail("callable private multiple results and cleanup");
	}
	uintptr_t owned = class_alloc(8);
	unsigned allocation = index_of(owned), deaths = managed_multi_deaths;
	struct managed_table owned_table = {managed_multi_drop, managed_multi_owned,
										NULL};
	struct managed_callable owned_callback = {owned, (uintptr_t)&owned_table};
	struct text *value =
		(void *)make((const unsigned char *)"owned", 5, NULL, 0);
	unsigned text_allocation = index_of((uintptr_t)value);
	managed_multi_argument_refs = 3;
	if (ManagedMultiOwnedCheck(owned_callback, value) != 42 ||
		live[allocation] || live[text_allocation] ||
		managed_multi_deaths != deaths + 1)
		fail("callable move across multiple results");
	struct managed_box *box = (void *)class_alloc(sizeof *box);
	box->text = (void *)make((const unsigned char *)"class", 5, NULL, 0);
	struct managed_table class_table = {managed_drop, managed_class_borrowed,
										NULL};
	struct managed_callable class_callback = {callback.data,
											  (uintptr_t)&class_table};
	if (ManagedMultiClassCheck(class_callback, box) != 42 || box->refs != 1 ||
		*(int32_t *)callback.data != 1)
		fail("callable class tuple cleanup");
	str_release((uintptr_t)box->text);
	raw_free((uintptr_t)box);
	value = (void *)make((const unsigned char *)"xborrowed", 9, NULL, 0);
	text_allocation = index_of((uintptr_t)value);
	if (ManagedMultiBorrowCheck(value) != 42 || live[text_allocation])
		fail("callable host borrowed result from owned temporary");
}

#define OWNED_CONTEXT_CONTROL 1
struct allocation { void *pointer; size_t size; int live; };
struct allocations { struct allocation blocks[4096]; unsigned count,freed; };
static struct allocations *current_allocations(void) {
	uintptr_t coro=meh_tls_coro_get();
	if(!coro) { fputs("owned context allocation without owner\n",stderr); _Exit(74); }
	return (void *)(uintptr_t)get((const unsigned char *)coro,288);
}
uintptr_t context_alloc(uint64_t size) __asm__("mehfn.runtimeRawAlloc");
uintptr_t context_alloc(uint64_t size) {
	struct allocations *state=current_allocations();
	if(!state || state->count==4096) { fputs("owned context allocation capacity\n",stderr); _Exit(74); }
	void *p=malloc(size ? size : 1); if(!p) _Exit(74);
	memset(p,0xa5,size); state->blocks[state->count++]=(struct allocation){p,(size_t)size,1};
	return (uintptr_t)p;
}
void context_free(uintptr_t pointer) __asm__("mehfn.runtimeRawFree");
void context_free(uintptr_t pointer) {
	if(!pointer) return;
	struct allocations *state=current_allocations();
	for(unsigned i=0;i<state->count;++i) {
		struct allocation *block=&state->blocks[i];
		if((uintptr_t)block->pointer!=pointer) continue;
		if(!block->live) { fputs("owned context double free\n",stderr); _Exit(74); }
		block->live=0; ++state->freed; memset(block->pointer,0xdd,block->size); return;
	}
	fprintf(stderr,"owned context unknown free: %llx (%u allocations)\n",(unsigned long long)pointer,state->count); _Exit(74);
}
// These providers are built with diagnostics disabled; an unexpected call
// must fail rather than count as coverage of an unexercised diagnostic path.
void memoryStatsAdd(int64_t index,int64_t delta) { (void)index; (void)delta; _Exit(75); }
void leakRegister(uint64_t address,int64_t kind,int64_t size) { (void)address; (void)kind; (void)size; _Exit(75); }
void leakUnregister(uint64_t address) { (void)address; _Exit(75); }
#define UNUSED_CALLBACK(name) void name(uint64_t) __asm__("mehfn." #name); void name(uint64_t value) { (void)value; _Exit(75); }
UNUSED_CALLBACK(resumeOwnedTeardown)
UNUSED_CALLBACK(chanTeardownFinish)
UNUSED_CALLBACK(mapTeardownFinish)
UNUSED_CALLBACK(anyBoxTeardownFinish)
uintptr_t owned_argv_sp,owned_argv_calls;
void context_nil(uint64_t file,int64_t line) __asm__("mehfn.nilDeref");
void context_nil(uint64_t file,int64_t line) { (void)file; (void)line; _Exit(76); }
void context_bounds(uint64_t list,int64_t index) __asm__("mehfn.listBounds");
void context_bounds(uint64_t list,int64_t index) { (void)list; (void)index; _Exit(76); }
// This programme creates no weak handles.
void context_weak(uint64_t value) __asm__("mehfn.weakNil");
void context_weak(uint64_t value) { (void)value; }

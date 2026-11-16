static void check_owned(int64_t depth,uintptr_t id)
{
	uint64_t counter[5]={0,0,0,UINT64_C(0x8123456789abcdef)+id,0};
	assert(prepare_owned(depth,(uintptr_t)counter,counter[3])==(uint64_t)depth);
	uint64_t hash=0; for(int64_t i=0;i<=depth;++i) hash=hash*17+(uint64_t)(i+1);
	assert(counter[0]==(uint64_t)(depth+1) && counter[1]==(uint64_t)(depth*(depth+1)/2) && !counter[2] && counter[4]==hash);
	struct allocations *state=current_allocations();
	assert(state->count && state->count==state->freed);
}
static void finish_owned(void)
{
	struct allocations *state=current_allocations();
	assert(state->count && state->count==state->freed);
	for(unsigned i=0;i<state->count;++i) free(state->blocks[i].pointer);
	memset(state,0,sizeof *state);
}

struct box { int32_t refs; uint64_t value; };
bool RefBox(uintptr_t address,int64_t refs,uint64_t value)
{
 unsigned i=index_of(address);if(!classes[i] || freed[i]) fail("imported class storage");
 const struct box *p=(void *)address;return p->refs==refs && p->value==value;
}
static unsigned case_count(void) { return 1; }
static void prepare(void)
{
 count=allocated=frees=0;end=(uintptr_t)(heap+cursor);
 for(unsigned i=0;i<7;i++) add(16,i<2 || i==6);
}
#if RECORD_CLASS_REFERENCE || RECORD_CLASS_OVERRIDE
static void before_destroy(unsigned i) { (void)i; }
#endif
static void before_free(unsigned i) { (void)i; }

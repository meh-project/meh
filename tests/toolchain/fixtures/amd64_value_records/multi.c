struct box { int32_t refs; uint64_t value; };
bool RefBox(uintptr_t address,int64_t refs,uint64_t value)
{
 unsigned i=index_of(address);if(!classes[i] || freed[i]) fail("multiple-result class storage");
 const struct box *p=(void *)address;return p->refs==refs && p->value==value;
}
static unsigned case_count(void) { return 6; }
static void prepare(void)
{
 count=allocated=frees=0;end=(uintptr_t)(heap+cursor);
 switch(kind) {
 case 1: case 5: break;
 case 2: for(unsigned i=0;i<5;i++) add(16,i==0);break;
 case 3: for(unsigned i=0;i<12;i++) add(16,i==0 || i==2);break;
 case 4: for(unsigned i=0;i<5;i++) add(16,i==0 || i==2);break;
 case 6: for(unsigned i=0;i<12;i++) add(16,i%3==0);break;
 default: fail("unknown multiple-result case");
 }
}
#if RECORD_CLASS_REFERENCE || RECORD_CLASS_OVERRIDE
static void before_destroy(unsigned i) { (void)i; }
#endif
static void before_free(unsigned i) { (void)i; }

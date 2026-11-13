struct box { int32_t refs; uint64_t value; };
bool RefBox(uintptr_t address,int64_t refs,uint64_t value)
{
 unsigned i=index_of(address);if(!classes[i] || freed[i]) fail("multiple-result class storage");
 const struct box *p=(void *)address;return p->refs==refs && p->value==value;
}
struct c_scalars { int64_t code; bool ok; double real; uint64_t sum; };
void CScalars(uint64_t a,uint64_t b,uint64_t c,uint64_t d,uint64_t e,uint64_t f,uint64_t g,double x,double y,double z,double u,double v,double w,double r,double s,double t,struct c_scalars *out)
{ *out=(struct c_scalars){-128,(a&1)!=0,1.0000000000000002,a+b+c+d+e+f+g+(uint64_t)(x+y+z+u+v+w+r+s+t)}; }
struct c_views { struct box *a,*b; bool ok; };
static unsigned views_calls;
void CViews(struct box *p,struct c_views *out)
{ if(!RefBox((uintptr_t)p,views_calls++%3==0 ? 1 : 3,p->value)) fail("C argument holds");*out=(struct c_views){p,p,true}; }
void CForwardViews(struct box *p,struct c_views *out)
{ if(!RefBox((uintptr_t)p,views_calls++%3==0 ? 2 : 3,p->value)) fail("forwarded C argument holds");*out=(struct c_views){p,p,true}; }
struct c_pair { uint64_t first,second; };
struct c_nest { struct c_pair pair; bool flag; };
struct c_records { struct c_nest nest; struct c_pair pair; bool ok; };
void CRecords(uint64_t value,struct c_records *out)
{ *out=(struct c_records){{{value,value+1},true},{value+2,value+3},(value&1)!=0}; }
struct c_cell { struct box *box; uint64_t tag; };
struct c_owned { struct box *box; struct c_cell cell; bool ok; };
void COwned(struct box *p,struct c_owned *out)
{ if(!RefBox((uintptr_t)p,1,p->value)) fail("C owned argument");p->refs+=2;*out=(struct c_owned){p,{p,p->value+1},true}; }
void CParts(struct box *p,struct c_owned *out)
{ if(!RefBox((uintptr_t)p,2,p->value)) fail("C mixed argument");p->refs++;*out=(struct c_owned){p,{p,p->value+1},true}; }
static unsigned case_count(void) { return 15; }
static void prepare(void)
{
 count=allocated=frees=views_calls=0;end=(uintptr_t)(heap+cursor);
 switch(kind) {
 case 1: case 5: case 7: case 11: break;
 case 2: for(unsigned i=0;i<5;i++) add(16,i==0);break;
 case 3: for(unsigned i=0;i<12;i++) add(16,i==0 || i==2);break;
 case 4: for(unsigned i=0;i<5;i++) add(16,i==0 || i==2);break;
 case 6: for(unsigned i=0;i<12;i++) add(16,i%3==0);break;
 case 8: case 12: add(16,true);break;
 case 9: case 13: for(unsigned i=0;i<6;i++) add(16,false);break;
 case 10: case 14: case 15: for(unsigned i=0;i<4;i++) add(16,i%2==0);break;
 default: fail("unknown multiple-result case");
 }
}
#if RECORD_CLASS_REFERENCE || RECORD_CLASS_OVERRIDE
static void before_destroy(unsigned i) { (void)i; }
#endif
static void before_free(unsigned i) { (void)i; }

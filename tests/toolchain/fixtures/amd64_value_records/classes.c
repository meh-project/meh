struct box { int32_t refs; uint64_t value; };
struct floatbox { int32_t refs; double value; };
struct floatonly { struct floatbox *box; };
struct holder { struct box *first,*second; bool mark; };
struct wrap { struct holder holder; bool tail; };
struct only { struct box *box; };
struct mix { struct box *box; double scalar; };
struct reverse { double scalar; struct box *box; };
_Static_assert(sizeof(struct box)==16 && sizeof(struct holder)==24 && sizeof(struct wrap)==32,"class/C layouts");
static struct box permanent={INT32_MAX,99};
bool RefBox(uintptr_t address,int64_t refs,uint64_t value)
{
 if(address==(uintptr_t)&permanent) return permanent.refs==refs && permanent.value==value;
 unsigned i=index_of(address);if(!classes[i] || freed[i]) fail("invalid class storage");
 const struct box *b=(void *)address;return b->refs==refs && b->value==value;
}
bool RefFloat(uintptr_t address,int64_t refs,double value)
{
 unsigned i=index_of(address);if(!classes[i] || freed[i]) fail("invalid floating class storage");
 const struct floatbox *b=(void *)address;return b->refs==refs && b->value==value;
}
bool Same
(uintptr_t first,uintptr_t second) { return first==second; }
uintptr_t Immortal(void) { return (uintptr_t)&permanent; }
/* C borrows inputs and returns an owned reference for each returned class field. */
struct holder CUse(struct holder p)
{
 if(p.first && !RefBox((uintptr_t)p.first,4,seed+41)) fail("C record argument hold");
 retain((uintptr_t)p.first);retain((uintptr_t)p.second);p.mark=!p.mark;return p;
}
struct wrap CWrap(struct wrap p)
{
 if(!p.tail || !RefBox((uintptr_t)p.holder.first,4,seed+42)) fail("C nested record hold");
 retain((uintptr_t)p.holder.first);retain((uintptr_t)p.holder.second);p.tail=false;return p;
}
struct floatonly CFloatOnly(struct floatonly p) { if(!RefFloat((uintptr_t)p.box,3,1.25)) fail("class fields must classify as pointers");retain((uintptr_t)p.box);return p; }
struct only COnly(struct only p) { if(!RefBox((uintptr_t)p.box,6,seed+41)) fail("C GP argument");retain((uintptr_t)p.box);return p; }
struct mix CMix(struct mix p) { if(!RefBox((uintptr_t)p.box,7,seed+41)) fail("C GP/SSE argument");retain((uintptr_t)p.box);p.scalar*=2;return p; }
struct reverse CReverse(struct reverse p) { if(!RefBox((uintptr_t)p.box,8,seed+41)) fail("C SSE/GP argument");retain((uintptr_t)p.box);p.scalar*=3;return p; }
static void check_scalar(struct holder p) { if(!RefBox((uintptr_t)p.first,9,seed+41)) fail("C scalar argument hold"); }
double CScalar(struct holder p) { check_scalar(p);return 1.25; }
bool CBool(struct holder p) { check_scalar(p);return true; }
int8_t CCode(struct holder p) { check_scalar(p);return -128; }
void CVoid(struct holder p) { check_scalar(p); }
uintptr_t DropFirst(uintptr_t address)
{
 struct holder *p=(void *)address;struct box *old=p->first;p->first=NULL;
 release((uintptr_t)old,NULL);return 1;
}
uint64_t CSnapshot(struct holder p,uint64_t changed)
{
 if(changed!=1 || !RefBox((uintptr_t)p.first,8,seed+41) || p.first!=p.second) fail("C argument snapshot");
 return p.first->value;
}
static void holder(void) { add(24,false); }
static void made(void) { add(16,true);holder(); }
static void outer(void) { add(16,false);holder();made(); }
static void prepare(void)
{
 count=allocated=frees=0;end=(uintptr_t)(heap+cursor);
 switch(kind) {
 case 1: add(16,true);for(unsigned i=0;i<8;i++) holder();break;
 case 2: made();made();made();outer();outer();holder();break;
 case 3: made();holder();holder();made();holder();holder();holder();made();holder();made();holder();break;
 case 4:
  if(seed&1) made();else holder();holder();for(unsigned i=0;i<4;i++) made();
  add(16,false);holder();holder();made();holder();break;
 case 5:
  made();holder();holder();outer();add(16,false);holder();add(16,false);holder();
  for(unsigned i=0;i<3;i++) add(8,false);
  for(unsigned i=0;i<6;i++) add(16,false);
  for(unsigned i=0;i<8;i++) holder();
  break;
 case 6: for(unsigned i=0;i<4;i++) holder();add(16,false);for(unsigned i=0;i<3;i++) holder();break;
 case 7: add(8,false);add(16,true);add(16,true);add(8,false);break;
 case 8: add(16,true);for(unsigned i=0;i<3;i++) add(8,false);break;
 default: fail("invalid case");
 }
}
static unsigned case_count(void) { return 8; }
static void before_free(unsigned index) { (void)index; }
#if RECORD_CLASS_REFERENCE || RECORD_CLASS_OVERRIDE
static void before_destroy(unsigned index) { (void)index; }
#endif

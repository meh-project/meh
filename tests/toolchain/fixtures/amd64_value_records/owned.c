struct leaf { int32_t refs; uint64_t value; double real; };
struct empty { int32_t refs; };
struct value { struct leaf *leaf; int64_t count; bool flag; };
struct pair { struct value *value; struct leaf *extra; };
struct owner { int32_t refs; bool mark; struct leaf *leaf; struct value *value; struct pair *pair; struct empty *empty; uint64_t tail; };
struct top { int32_t refs; struct owner *first,*second; struct pair *value; };
struct container { struct owner *owner; uint64_t number; };
_Static_assert(sizeof(struct leaf)==24 && sizeof(struct empty)==4 && sizeof(struct value)==24 && sizeof(struct pair)==16,"owned field layouts");
_Static_assert(sizeof(struct owner)==48 && offsetof(struct owner,mark)==4 && offsetof(struct owner,leaf)==8 && sizeof(struct top)==32,"class layouts");
enum type { VALUE,PAIR,LEAF,EMPTY,OWNER,TOP,CONTAINER };
static enum type types[128];
static void live(uintptr_t address,enum type type)
{
 unsigned i=index_of(address);if(types[i]!=type || freed[i]) fail("invalid or freed field storage");
}
bool RefLeaf(uintptr_t address,int64_t refs,uint64_t value)
{
 live(address,LEAF);const struct leaf *p=(void *)address;return p->refs==refs && p->value==value && p->real==1.0000000000000002;
}
bool RefEmpty(uintptr_t address,int64_t refs) { live(address,EMPTY);return ((struct empty *)address)->refs==refs; }
bool CheckDefault(uintptr_t address)
{
 live(address,OWNER);const struct owner *p=(void *)address;
 live((uintptr_t)p->value,VALUE);live((uintptr_t)p->pair,PAIR);live((uintptr_t)p->pair->value,VALUE);
 return p->refs==1 && !p->mark && !p->leaf && !p->empty && !p->tail && p->value!=p->pair->value && !p->value->leaf && !p->value->count && !p->value->flag && !p->pair->extra && !p->pair->value->leaf && !p->pair->value->count && !p->pair->value->flag;
}
bool CheckOwner(uintptr_t address,int64_t refs,int64_t leaf_refs,uint64_t source)
{
 live(address,OWNER);const struct owner *p=(void *)address;
 live((uintptr_t)p->value,VALUE);live((uintptr_t)p->pair,PAIR);live((uintptr_t)p->pair->value,VALUE);live((uintptr_t)p->empty,EMPTY);
 return p->refs==refs && p->mark && p->tail==source+71 && p->value!=p->pair->value && p->leaf==p->value->leaf && p->leaf==p->pair->value->leaf && p->leaf==p->pair->extra && p->value->count==-128 && p->pair->value->count==-127 && p->value->flag && p->pair->value->flag && RefLeaf((uintptr_t)p->leaf,leaf_refs,source+41) && RefEmpty((uintptr_t)p->empty,1);
}
uint64_t Observe(struct owner *p) { if(!CheckOwner((uintptr_t)p,4,4,seed)) fail("class argument hold");return p->tail; }
struct owner *Borrowed(struct owner *p) { return p; }
struct owner *OwnedAlias(struct owner *p) { retain((uintptr_t)p);return p; }
struct container CContainer(struct container p)
{
 if(p.owner->refs!=5 || p.number!=seed+5) fail("opaque managed class in C record");
 retain((uintptr_t)p.owner);p.number++;return p;
}
struct observed_class { uintptr_t address; int32_t refs; unsigned owners; };
static struct observed_class observed[128][8];
static uintptr_t values[128][4];
static unsigned observed_count[128],value_count[128];
static bool observed_root[128];
#if RECORD_CLASS_REFERENCE || RECORD_CLASS_OVERRIDE
static void remember_class(unsigned parent,void *address)
{
 if(!address) return;
 for(unsigned j=0;j<observed_count[parent];j++) if(observed[parent][j].address==(uintptr_t)address) { observed[parent][j].owners++;return; }
 if(observed_count[parent]>=8) fail("ownership observation capacity");
 struct observed_class *p=&observed[parent][observed_count[parent]++];p->address=(uintptr_t)address;p->refs=*(int32_t *)address;p->owners=1;
}
static void remember_value(unsigned parent,void *address)
{
 if(!address) return;
 unsigned i=index_of((uintptr_t)address);
 if(value_count[parent]>=4) fail("record observation capacity");
 values[parent][value_count[parent]++]=(uintptr_t)address;
 if(types[i]==VALUE) remember_class(parent,((struct value *)address)->leaf);
 else if(types[i]==PAIR) { remember_value(parent,((struct pair *)address)->value);remember_class(parent,((struct pair *)address)->extra); }
 else fail("invalid owned record");
}
static void before_destroy(unsigned i)
{
 observed_root[i]=true;observed_count[i]=value_count[i]=0;void *address=(void *)addresses[i];
 if(types[i]==OWNER) {
  struct owner *p=address;remember_class(i,p->leaf);remember_value(i,p->value);remember_value(i,p->pair);remember_class(i,p->empty);
 }
 if(types[i]==TOP) { struct top *p=address;remember_class(i,p->first);remember_class(i,p->second);remember_value(i,p->value); }
}
#endif
static void before_free(unsigned i)
{
 void *address=(void *)addresses[i];
 switch(types[i]) {
 case VALUE: if(((struct value *)address)->leaf) fail("uncleared value field");break;
 case PAIR: if(((struct pair *)address)->value || ((struct pair *)address)->extra) fail("uncleared pair fields");break;
 case OWNER: {
  struct owner *p=address;if(p->leaf || p->value || p->pair || p->empty) fail("uncleared class fields");break;
 }
 case TOP: {
  struct top *p=address;if(p->first || p->second || p->value) fail("uncleared top fields");break;
 }
 case CONTAINER: if(((struct container *)address)->owner) fail("uncleared container field");break;
 case LEAF: case EMPTY: break;
 }
 if(!observed_root[i]) return;
 for(unsigned j=0;j<value_count[i];j++) if(!freed[index_of(values[i][j])]) fail("owned record freed after parent");
 for(unsigned j=0;j<observed_count[i];j++) {
  const struct observed_class *p=&observed[i][j];unsigned child=index_of(p->address);
  if(!freed[child] && (*(int32_t *)p->address<=0 || *(int32_t *)p->address>p->refs-(int32_t)p->owners)) fail("class fields released after parent");
 }
}
static void add_type(enum type type)
{
 static const unsigned widths[]={24,16,24,4,48,32,16};
 types[count]=type;add(widths[type],type==LEAF || type==EMPTY || type==OWNER || type==TOP);
}
static void zero_owner(void) { add_type(OWNER);add_type(VALUE);add_type(PAIR);add_type(VALUE); }
static void pair_copy(void) { add_type(PAIR);add_type(VALUE); }
static void pair_new(void) { add_type(PAIR);add_type(VALUE);add_type(VALUE); }
static void made(void) { zero_owner();add_type(LEAF);add_type(VALUE);pair_new();add_type(EMPTY); }
static void prepare(void)
{
 count=allocated=frees=0;memset(observed_root,0,sizeof observed_root);end=(uintptr_t)(heap+cursor);
 switch(kind) {
 case 1: zero_owner();made();add_type(VALUE);pair_copy();add_type(VALUE);pair_copy();add_type(VALUE);pair_copy();break;
 case 2: made();add_type(VALUE);made();pair_copy();made();pair_copy();add_type(VALUE);made();pair_copy();add_type(VALUE);made();break;
 case 3: zero_owner();add_type(LEAF);add_type(VALUE);add_type(VALUE);pair_new();pair_copy();add_type(EMPTY);zero_owner();add_type(VALUE);pair_copy();break;
 case 4: made();made();add_type(VALUE);made();made();made();made();pair_copy();break;
 case 5: made();for(unsigned i=0;i<3;i++) add_type(CONTAINER);break;
 case 6: if(seed&1) made();else zero_owner();for(unsigned i=0;i<5;i++) made();break;
 case 7: made();made();add_type(VALUE);made();break;
 case 8: add_type(TOP);pair_copy();made();pair_new();break;
 default: fail("invalid owned-field case");
 }
}
static unsigned case_count(void) { return 8; }

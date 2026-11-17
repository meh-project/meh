// Scalar-only checked frames use their independently compiled producer.
#ifdef OWNED_SOURCE_DIAGNOSTICS
#ifdef LLVM_CONTROL
extern int64_t scalar_diagnostic(int64_t,int64_t) __asm__("mehfn.Divide");
#else
extern int64_t scalar_diagnostic(int64_t,int64_t) __asm__("scalar_diagnostics.Divide");
#endif
#endif
struct owned_node { int32_t refs; int64_t value; uint64_t bits; uintptr_t next,children; };
_Static_assert(sizeof(struct owned_node)==40,"owned class layout");
extern uint64_t RunOwned(int64_t,uint64_t,int64_t,uintptr_t) __asm__(PREFIX "RunOwned");
extern int64_t OwnedDeaths(void) __asm__(PREFIX "OwnedDeaths");
extern int64_t OwnedMismatch(void) __asm__(PREFIX "OwnedMismatch");
extern uint64_t run_owned(uint64_t,uint64_t,uint64_t,uintptr_t);
struct owned_string { int32_t refs; uintptr_t data; int64_t capacity,length; };
_Static_assert(sizeof(struct owned_string)==32,"owned string layout");
static uintptr_t owned_string_address;
static uint64_t owned_string_bits;
static int64_t owned_string_length;
#if defined(OWNED_NATIVE_PROVIDER) && !defined(LLVM_CONTROL)
extern int32_t owned_compare(uint64_t,uint64_t) __asm__("mehfn.strCmp");
extern void owned_set_args(int64_t,uintptr_t) __asm__("mehfn.runtimeSetArgs");
extern void owned_test_stats(uintptr_t) __asm__("mehfn.OwnedTestStats");
extern void owned_leak_register(uintptr_t,int64_t,int64_t) __asm__("mehfn.leakRegister");
#else
extern int32_t owned_compare(uint64_t,uint64_t) __asm__("provider.StrCmp");
extern void owned_set_args(int64_t,uintptr_t) __asm__("provider.RuntimeSetArgs");
#endif
uintptr_t owned_argv_sp,owned_argv_calls,owned_string_sp;
static const char *owned_argv_values[]={"compiler","a","bbb","ccccccccc","dd","eeeee",NULL};
static uintptr_t owned_coro[(OWNED_CLEANUP_OFFSET+15)/8];
static uintptr_t owned_exec[(OWNED_EXEC_SIZE+7)/8];
static uintptr_t *owned_current;
#ifdef OWNED_NUMERIC_CONTROL
#define OWNED_MAX_BLOCKS 65536
static unsigned owned_format_specs;
#else
#define OWNED_MAX_BLOCKS 8192
#endif
static void *owned_blocks[OWNED_MAX_BLOCKS];
static size_t owned_sizes[OWNED_MAX_BLOCKS];
static unsigned char owned_live[OWNED_MAX_BLOCKS],owned_registered[OWNED_MAX_BLOCKS];
static unsigned owned_count,owned_freed,owned_nodes,owned_callbacks,owned_boxes,owned_box_contexts,owned_box_unregistrations;
#ifdef OWNED_BUFFER_CONTROL
static unsigned owned_buffers;
#endif
#ifdef OWNED_COLLECTION_CONTROL
static unsigned owned_maps,owned_sets,owned_map_contexts,owned_map_registrations,owned_collection_depth;
static uint64_t owned_map_capacity;
extern void map_teardown(uint64_t) __asm__("mehfn.mapTeardownFinish");
#ifdef LLVM_CONTROL
extern void collection_nil(uint64_t,uintptr_t,uintptr_t) __asm__("provider.MapSet");
#else
extern void collection_nil(uint64_t,uintptr_t,uintptr_t) __asm__("mehfn.mapSet");
#endif
#endif
#ifdef OWNED_ANY_CONTROL
extern void any_teardown(uint64_t) __asm__("mehfn.anyBoxTeardownFinish");
#endif
#ifdef OWNED_CALLABLE_CONTROL
static int owned_callable_mode;
#endif
#ifdef OWNED_OPEN_CALLABLE_CONTROL
struct open_callable { uintptr_t data,table; };
#ifdef LLVM_CONTROL
#define OPEN_MAKER "mehfn.makers.MakeReader"
#define OPEN_READER_PREFIX "mehfn.readers."
#else
#define OPEN_MAKER "makers.MakeReader"
#define OPEN_READER_PREFIX "readers."
#endif
#ifdef OWNED_OPEN_INTERFACE_CONTROL
#define OPEN_READER OPEN_READER_PREFIX "ReadView"
#else
#define OPEN_READER OPEN_READER_PREFIX "ReadFn"
#endif
extern struct open_callable OpenMakeReader(uintptr_t) __asm__(OPEN_MAKER);
extern uint64_t OpenReadFn(struct open_callable,int64_t) __asm__(OPEN_READER);
extern void ResetOpen(void) __asm__(PREFIX "ResetOpen");
extern uint64_t run_open_callable(uint64_t,uintptr_t);
static uint64_t open_case(uint64_t n,uintptr_t text);
#ifndef LLVM_CONTROL
static void open_contract_controls(void);
#endif
#endif
static int64_t owned_next_free;
static uint64_t owned_stats[16];
uintptr_t meh_tls_coro_get(void) { (void)meh_stack_limit(); return (uintptr_t)owned_current; }
uintptr_t owned_alloc(uint64_t size) __asm__("mehfn.runtimeRawAlloc");
uintptr_t owned_alloc(uint64_t size) {
 uintptr_t sp; __asm__ volatile("mov %%rsp,%0" : "=r"(sp));
 uintptr_t entry=owned_string_sp ? owned_string_sp : owned_argv_sp;
 if(entry && (sp>entry || entry-sp>768)) {
  fprintf(stderr,"provider stack: entry=%llx allocator=%llx bytes=%lld\n",(unsigned long long)entry,(unsigned long long)sp,(long long)(entry-sp));
  fail("provider exceeds callback frame margin");
 }
 if (owned_count==OWNED_MAX_BLOCKS) fail("owned allocation tracking capacity");
 void *p=malloc(size ? size : 1); if (!p) fail("owned allocation");
 if (active && (uintptr_t)p>=(uintptr_t)active && (uintptr_t)p<moving_top) fail("allocator returned a movable address");
 memset(p,0xA5,size);
 owned_blocks[owned_count]=p; owned_sizes[owned_count]=size; owned_registered[owned_count]=0; owned_live[owned_count++]=1;
 return (uintptr_t)p;
}
void owned_free(uintptr_t address) __asm__("mehfn.runtimeRawFree");
void owned_free(uintptr_t address) {
 if (!address) return;
 unsigned i=0; for (;i<owned_count && (uintptr_t)owned_blocks[i]!=address;++i) {}
 if (i==owned_count || !owned_live[i]) fail("unknown/double owned free");
 if (owned_registered[i]) fail("free before leak unregistration");
 if (address==owned_string_address) {
  struct owned_string *p=(void *)address;
  if(p->refs || p->capacity || p->length!=owned_string_length) fail("string cleanup header");
 }
#ifdef OWNED_COLLECTION_CONTROL
 if(owned_sizes[i]==88 || owned_sizes[i]==64) {
  uint32_t refs; uint64_t fields[11]={0};
  memcpy(&refs,(void *)address,4); memcpy(fields,(void *)address,owned_sizes[i]);
  unsigned map=owned_sizes[i]==88,flag=(unsigned)fields[map ? 3 : 2];
  uint64_t count=fields[map ? 4 : 3],capacity=fields[map ? 5 : 4];
  uint64_t expected_count=flag ? 1u : owned_collection_depth;
  if(map && fields[2]==16) expected_count=0;
  if(refs || fields[1]!=8 || (map && fields[2]!=8 && fields[2]!=16) || flag>1 ||
     capacity<16 || (capacity&(capacity-1)) || count!=expected_count)
   fail("collection header or ownership count");
  unsigned first=map ? 6 : 5,arrays=map ? 3 : 2;
  for(unsigned a=first;a<first+arrays;++a) {
   unsigned data=0; for(;data<owned_count && (uintptr_t)owned_blocks[data]!=fields[a];++data) {}
   uint64_t width=map && a==8 ? fields[2] : 8;
   if(data==owned_count || owned_live[data] || owned_sizes[data]!=capacity*width)
    fail("collection array layout or cleanup order");
  }
  if(map) { ++owned_maps; if(fields[10]) owned_map_capacity=capacity; }
  else ++owned_sets;
 }
 if(owned_sizes[i]==24) {
  uint64_t fields[3]; memcpy(fields,(void *)address,sizeof fields);
  unsigned owner=0; for(;owner<owned_count && (uintptr_t)owned_blocks[owner]!=fields[0];++owner) {}
  if(owner==owned_count || owned_live[owner] || owned_sizes[owner]!=88 || fields[1]!=owned_map_capacity || fields[2])
   fail("map teardown continuation or cleanup order");
  ++owned_map_contexts;
 }
#endif
#ifdef OWNED_BUFFER_CONTROL
 if(owned_sizes[i]==24) {
  uintptr_t data; int64_t length,capacity;
  memcpy(&data,(void *)address,8); memcpy(&length,(void *)(address+8),8); memcpy(&capacity,(void *)(address+16),8);
  unsigned owner=0; for(;owner<owned_count && (uintptr_t)owned_blocks[owner]!=data;++owner) {}
  if(length || capacity<=0 || owner==owned_count || owned_live[owner] || owned_sizes[owner]!=(uint64_t)capacity)
   fail("affine buffer header or payload cleanup order");
  ++owned_buffers;
 }
#endif
#ifdef OWNED_ANY_CONTROL
 if (owned_sizes[i]==32 && address!=owned_string_address) {
  uint32_t refs; uintptr_t release,descriptor,payload;
  memcpy(&refs,(void *)address,4); memcpy(&release,(void *)(address+8),8);
  memcpy(&descriptor,(void *)(address+16),8); memcpy(&payload,(void *)(address+24),8);
  if(!refs && !release && !descriptor && !payload) { ++owned_boxes; }
  else {
   unsigned owner=0; for(;owner<owned_count && (uintptr_t)owned_blocks[owner]!=release;++owner) {}
   uint64_t next; memcpy(&next,(void *)address,8);
#ifdef OWNED_COLLECTION_CONTROL
   if(descriptor==(uintptr_t)map_teardown) {
    if(next || owner==owned_count || !owned_live[owner] || owned_sizes[owner]!=24 || payload || owned_coro[OWNED_CLEANUP_OFFSET/8])
     fail("map cleanup registration");
    ++owned_map_registrations;
   } else
#endif
   {
   if(next || owner==owned_count || !owned_live[owner] || owned_sizes[owner]!=32 ||
      descriptor!=(uintptr_t)any_teardown || payload || owned_coro[OWNED_CLEANUP_OFFSET/8])
    fail("boxed cleanup context or detached payload");
   ++owned_box_contexts;
   }
  }
 }
#endif
 if (owned_sizes[i]==8
#if defined(OWNED_BUFFER_CONTROL) || defined(OWNED_NUMERIC_CONTROL)
     && owned_string_address && address==((struct owned_string *)owned_string_address)->data
#endif
     ) {
  uint64_t bits; memcpy(&bits,(void *)address,8);
  if(bits!=owned_string_bits) fail("string payload changed during migration");
 }
#ifdef OWNED_NUMERIC_CONTROL
 if(owned_sizes[i]==72 && *(int32_t *)address==0) {
  int64_t *fields=(void *)address;
  if(fields[1]!=103 || fields[2] || fields[3] || fields[4] || fields[5] || fields[6] || fields[7] || fields[8]!=-1)
   fail("formatter specification layout or lifetime");
  ++owned_format_specs;
 }
#endif
 if (owned_sizes[i]==sizeof(struct owned_node)
#ifdef OWNED_NUMERIC_CONTROL
     && ((struct owned_node *)address)->refs==INT32_MAX
#endif
     ) {
  struct owned_node *p=(void *)address;
  if (p->refs!=INT32_MAX || p->value!=owned_next_free++ || p->next || p->children)
   fail("class cleanup order, header or detached fields");
  ++owned_nodes;
 }
#ifdef OWNED_CALLABLE_CONTROL
 /* Other modes allocate list payloads of these sizes. Mode 9 contains only
    the string and the two known callable capture layouts. */
 if (owned_callable_mode && (owned_sizes[i]==16 || owned_sizes[i]==24)) {
  int32_t refs; uintptr_t capture;
  memcpy(&refs,(void *)address,4); memcpy(&capture,(void *)(address+8),8);
  if(refs || capture) fail("callable cleanup header or detached capture");
  if(owned_sizes[i]==24) {
   memcpy(&capture,(void *)(address+16),8);
   if(capture) fail("callable table capture was not detached");
  }
  ++owned_callbacks;
 }
#endif
 owned_live[i]=0; ++owned_freed; memset((void *)address,0xDD,owned_sizes[i]);
}
void memoryStatsAdd(int64_t index,int64_t delta) { if(index<0 || index>=16 || delta<0) fail("diagnostic ABI"); owned_stats[index]+=(uint64_t)delta; }
static unsigned owned_index(uintptr_t address) {
 unsigned i=0; for(;i<owned_count && (uintptr_t)owned_blocks[i]!=address;++i) {}
 if(i==owned_count || !owned_live[i]) fail("diagnostic address is not live");
 return i;
}
void leakRegister(uint64_t address,int64_t kind,int64_t size) {
 unsigned i=owned_index(address);
 int string=0;
 int byte_storage=0;
#if defined(OWNED_BUFFER_CONTROL) || defined(OWNED_STRING_CONTROL)
 if(kind==1 && owned_sizes[i]==16) {
  uint32_t refs; uintptr_t items;
  memcpy(&refs,(void *)(uintptr_t)address,4); memcpy(&items,(void *)(uintptr_t)(address+8),8);
  unsigned data=owned_index(items);
  byte_storage=refs==1 && size>=16 && (uint64_t)(size-16)<=owned_sizes[data];
 }
#endif
 if(kind==0 && owned_sizes[i]==32) {
  struct owned_string *s=(void *)(uintptr_t)address;
#ifdef OWNED_STRING_CONTROL
  if(address==owned_string_address) string=size==56+s->capacity;
  else {
   uintptr_t base; memcpy(&base,(void *)(s->data-8),8);
   unsigned storage=owned_index(base);
   string=size==32+(int64_t)owned_sizes[storage];
  }
#else
  string=size==56+s->capacity;
#endif
  if(address!=owned_string_address) {
   int matched=0;
   for(unsigned a=1;a<6;++a) if(s->length==(int64_t)strlen(owned_argv_values[a]) &&
       !memcmp((void *)s->data,owned_argv_values[a],(size_t)s->length)) matched=1;
#ifdef OWNED_GLOBAL_CONTROL
   if(s->length==12 && !memcmp((void *)s->data,"globalglobal",12)) matched=1;
#endif
#ifdef OWNED_STRING_CONTROL
   matched=1; /* Source and C payload controls verify arbitrary binary strings. */
#endif
   if(!matched || s->refs!=1 || s->capacity<s->length+1) fail("argv string layout or copied payload");
  }
 }
 if(owned_registered[i] || size<0 || (!string && !byte_storage && ((uint64_t)size!=owned_sizes[i] ||
    !((kind==4 && size==40)
#ifdef OWNED_NUMERIC_CONTROL
      || (kind==4 && size==72)
#endif
      || (kind==1 && size>=32 && (size-32)%8==0)
#ifdef OWNED_COLLECTION_CONTROL
      || (kind==2 && size==88) || (kind==3 && size==64)
#endif
#ifdef OWNED_CALLABLE_CONTROL
      || (owned_callable_mode && kind==4 && (size==16 || size==24))
#endif
    ))))
  fail("duplicate or malformed leak registration");
 owned_registered[i]=1;
}
void leakResize(uint64_t address,int64_t size) {
 unsigned i=owned_index(address);
 if(!owned_registered[i] || owned_sizes[i]!=sizeof(struct owned_string)) fail("resize of untracked string");
 struct owned_string *s=(void *)(uintptr_t)address;
 uintptr_t base; memcpy(&base,(void *)(s->data-8),8);
 unsigned storage=owned_index(base);
 if(size!=32+(int64_t)owned_sizes[storage]) fail("resized string allocation size");
}
void leakUnregister(uint64_t address) {
 unsigned i=owned_index(address);
 if(!owned_registered[i]) {
#ifdef OWNED_ANY_CONTROL
  /* Production boxes use raw allocation. The production registry permits
     their generic release to unregister an address without a tracking entry. */
  if(owned_sizes[i]==32 && address!=owned_string_address) {
   uint32_t refs; uintptr_t release,descriptor,payload;
   memcpy(&refs,(void *)address,4); memcpy(&release,(void *)(address+8),8);
   memcpy(&descriptor,(void *)(address+16),8); memcpy(&payload,(void *)(address+24),8);
   if(!refs && release && !descriptor && payload==owned_string_address) {
    ++owned_box_unregistrations; return;
   }
  }
#endif
  fail("unregistered diagnostic object");
 }
 owned_registered[i]=0;
}
void owned_weak(uintptr_t address) __asm__("mehfn.weakNil");
void owned_weak(uintptr_t address) { (void)address; }
void owned_nil(uint64_t file,int64_t line) __asm__("mehfn.nilDeref");
#ifndef OWNED_SOURCE_DIAGNOSTICS
void owned_nil(uint64_t file,int64_t line) { (void)file; (void)line; fail("unexpected nil"); }
#endif
void strBounds(uint64_t value,int64_t index) { (void)value; (void)index; fail("unexpected string bounds failure"); }
#if defined(LLVM_CONTROL) && defined(OWNED_NUMERIC_CONTROL) && !defined(OWNED_SOURCE_DIAGNOSTICS)
void owned_divzero(uint64_t file,int64_t line) __asm__("mehfn.divZero");
void owned_divzero(uint64_t file,int64_t line) { (void)file; (void)line; fail("unexpected numeric division by zero"); }
#endif
void owned_bounds(uint64_t list,int64_t index) __asm__("mehfn.listBounds");
void owned_bounds(uint64_t list,int64_t index) { (void)list; (void)index; fail("unexpected list bounds"); }
void unavailable_callback(uint64_t value) { (void)value; fail("unsupported runtime callback used"); }
void unused_resume(uint64_t x) __asm__("mehfn.resumeOwnedTeardown");
void unused_channel(uint64_t x) __asm__("mehfn.chanTeardownFinish");
void unused_map(uint64_t x) __asm__("mehfn.mapTeardownFinish");
void unused_any(uint64_t x) __asm__("mehfn.anyBoxTeardownFinish");
void unused_resume(uint64_t x) { unavailable_callback(x); }
void unused_channel(uint64_t x) { unavailable_callback(x); }
#ifndef OWNED_COLLECTION_CONTROL
void unused_map(uint64_t x) { unavailable_callback(x); }
#endif
#ifndef OWNED_ANY_CONTROL
void unused_any(uint64_t x) { unavailable_callback(x); }
#endif
#ifdef OWNED_EXPORT_CONTROL
struct export_pair { uintptr_t items,problem; };
struct export_wide { double real; uint64_t word; };
struct export_memory { uint64_t a,b,c; };
struct export_float_pair { double a,b; };
extern struct export_pair ExportPair(int64_t,uint64_t,uintptr_t) __asm__(PREFIX "ExportPair");
extern uint64_t ConsumeExportPair(uintptr_t,uintptr_t,int64_t) __asm__(PREFIX "ConsumeExportPair");
extern struct export_wide ExportWide(int64_t,double,double,double,double,double,double,double,double,double,
                                     uint64_t,uint64_t,uint64_t,uint64_t,uint64_t,uint64_t) __asm__(PREFIX "ExportWide");
extern struct export_memory ExportMemory(int64_t,uint64_t) __asm__(PREFIX "ExportMemory");
extern uint64_t CheckExportMemory(int64_t,uint64_t) __asm__(PREFIX "CheckExportMemory");
extern struct export_float_pair ExportFloatPair(int64_t,double,double) __asm__(PREFIX "ExportFloatPair");
extern struct export_pair run_export_pair(int64_t,uint64_t,uintptr_t);
extern struct export_wide run_export_wide(int64_t,double,double,double,double,double,double,double,double,double,
                                        uint64_t,uint64_t,uint64_t,uint64_t,uint64_t,uint64_t);
extern uint64_t run_export_memory(int64_t,uint64_t);
extern struct export_float_pair run_export_fp(int64_t,double,double);
uint64_t check_export_memory(int64_t n,uint64_t bait) {
#ifdef LLVM_CONTROL
 return CheckExportMemory(n,bait);
#else
 /* Force a described frame chain around this caller-created result area. */
 void *volatile frame=__builtin_frame_address(0); (void)frame;
 struct export_memory result=ExportMemory(n,bait);
 if(result.a!=bait+(uint64_t)n || result.b!=result.a+1 || result.c!=result.a+2)
  fail("C memory result changed across stack growth");
 return result.a;
#endif
}
#endif
#ifdef OWNED_BORROW_CONTROL
#ifndef OWNED_BORROW_DEPTH
#define OWNED_BORROW_DEPTH 384
#endif
extern uint64_t BorrowedOwnerAlias(int64_t,struct owned_node *) __asm__(PREFIX "BorrowedOwnerAlias");
extern uint64_t run_borrowed_alias(int64_t,uint64_t);
uint64_t check_borrowed_alias(int64_t n,uint64_t bait) {
 void *volatile frame=__builtin_frame_address(0); (void)frame;
 struct owned_node node={INT32_MAX,7,bait,0,0};
 uint64_t value=BorrowedOwnerAlias(n,&node);
 if(value!=bait+14*(uint64_t)(n+1) || node.refs!=INT32_MAX || node.value!=7 || node.bits!=bait)
  fail("borrowed C frame header or local aliases lost during migration");
 return value;
}
#endif
static void owned_controls(void) {
#if defined(OWNED_NATIVE_PROVIDER) && !defined(LLVM_CONTROL)
 owned_test_stats((uintptr_t)owned_stats);
#endif
#ifdef OWNED_DIAGNOSTIC_KIND
 source_diagnostic_control();
#endif
#ifdef OWNED_SOURCE_DIAGNOSTICS
 if(scalar_diagnostic(4,2)!=12) fail("scalar diagnostic frame arguments or result");
#endif
#ifdef OWNED_COLLECTION_NIL_CONTROL
 uint64_t key=0,value=0;
 collection_nil(0,(uintptr_t)&key,(uintptr_t)&value);
 fail("nil map returned");
#endif
#ifdef OWNED_MIXED_CONTROL
 /* The unsafe source captures a live parent frame, including when LLVM
    inlines its small wrapper into the public entry. Keep this C parent. */
 void *volatile current_frame=__builtin_frame_address(0); (void)current_frame;
#endif
 const unsigned depths[]={0,1,4,160};
 const unsigned char compare_bytes[][8]={"","middle","middle",{'m','i','d','d','l','e','z','z'},{'m','i',0,'d','l','e'},{255}};
 const unsigned compare_lengths[]={0,4,6,8,6,1};
 struct owned_string middle={INT32_MAX,(uintptr_t)"middle",0,6};
 if(owned_compare(0,0)!=0) fail("nil comparison result");
 unsigned moves=2;
#ifdef LLVM_CONTROL
 moves=1;
#endif
 unsigned modes=19;
#ifdef OWNED_MIXED_CONTROL
 modes=27;
#endif
 unsigned first_mode=0;
#if defined(OWNED_ANY_CONTROL) || defined(OWNED_BUFFER_CONTROL) || defined(OWNED_COLLECTION_CONTROL) || defined(OWNED_NUMERIC_CONTROL)
 /* The heap transport cases uses the existing string-owner path and exact heap ledger. */
 first_mode=9; modes=10;
#endif
 for (unsigned moving=0;moving<moves;++moving) for(unsigned mode=first_mode;mode<modes;++mode) for(unsigned d=0;d<4;++d) {
#ifdef OWNED_NUMERIC_CONTROL
  owned_format_specs=0;
#endif
  unsigned n=depths[d],nodes=mode>=9 ? 0 : mode>=5 ? 1 : n+(mode>=3); uint64_t bait=UINT64_C(0x8123456789abcdef);
  if(mode==19) nodes=n+1;
  if(mode==20 || mode==21 || mode==25) nodes=1;
  uint64_t destroys=owned_stats[10]; (void)destroys; owned_next_free=0; owned_nodes=owned_callbacks=owned_boxes=owned_box_contexts=owned_box_unregistrations=0; memset(owned_coro,0,sizeof owned_coro); owned_current=owned_coro;
#ifdef OWNED_BUFFER_CONTROL
  owned_buffers=0;
#endif
#ifdef OWNED_COLLECTION_CONTROL
  owned_maps=owned_sets=owned_map_contexts=owned_map_registrations=0; owned_collection_depth=n; owned_map_capacity=0;
#endif
#ifdef OWNED_CALLABLE_CONTROL
  owned_callable_mode=mode==9;
#endif
  memset(owned_exec,0,sizeof owned_exec); owned_coro[0]=(uintptr_t)owned_exec;
  if (moving) { capacity=65536; active=malloc(capacity); if(!active) fail("owned stack allocation"); moving_top=(uintptr_t)active+capacity; bait=moving_top-128; limit=moving_top-2048; migrations=0; }
  owned_string_address=0;
  owned_argv_sp=0;
  owned_argv_calls=0;
  unsigned args=d<2 ? d : 5;
  if(mode==11) owned_set_args(args+1,(uintptr_t)owned_argv_values);
  int compare=-1;
  if(mode==9 || mode==10 || (mode>=13 && mode<19) || (mode>=22 && mode<=24)
#ifdef OWNED_EXPORT_CONTROL
     || mode==7
#endif
     ) {
   /* Transfer one owned, capacity-zero string to the ordinary source parameter.
      Its payload resembles a stack address but must remain bit-for-bit intact. */
   uintptr_t data=owned_alloc(8); owned_string_bits=bait; owned_string_length=8;
   if(mode>=13 && mode<19) {
    unsigned c=mode-13; owned_string_length=compare_lengths[c];
    memcpy(&owned_string_bits,compare_bytes[c],8);
    size_t common=owned_string_length<6 ? (size_t)owned_string_length : 6;
    compare=memcmp(compare_bytes[c],"middle",common);
    if(!compare) compare=(owned_string_length>6)-(owned_string_length<6);
   }
   memcpy((void *)data,&owned_string_bits,8);
   owned_string_address=owned_alloc(32); struct owned_string *s=(void *)owned_string_address;
   s->refs=1; s->data=data; s->capacity=0; s->length=owned_string_length;
   if(OWNED_DIAGNOSTICS) {
#if defined(OWNED_NATIVE_PROVIDER) && !defined(LLVM_CONTROL)
    owned_leak_register(owned_string_address,0,56);
#else
    leakRegister(owned_string_address,0,56);
#endif
   }
  }
  if(mode>=12 && mode<19 && owned_compare(owned_string_address,(uintptr_t)&middle)!=((compare>0)-(compare<0))) fail("C signed comparison result");
  uint64_t value;
#ifdef OWNED_OPEN_CALLABLE_CONTROL
  if(mode==9) {
   ResetOpen();
#ifndef LLVM_CONTROL
   if(moving) value=run_open_callable(n,owned_string_address); else
#endif
   value=open_case(n,owned_string_address);
  } else
#endif
#ifdef OWNED_EXPORT_CONTROL
  if(mode==7) {
   struct export_pair pair;
   struct export_wide wide;
   struct export_float_pair floating;
#ifndef LLVM_CONTROL
   if(moving) {
    pair=run_export_pair(n,bait,owned_string_address);
    wide=run_export_wide(n,1.5,2.5,3.5,4.5,5.5,6.5,7.5,8.5,9.5,1,2,3,4,5,bait);
    if(run_export_memory(n,bait)!=bait+n) fail("C moving memory result");
    floating=run_export_fp(n,3.25,6.5);
   } else
#endif
   {
    pair=ExportPair(n,bait,owned_string_address);
    wide=ExportWide(n,1.5,2.5,3.5,4.5,5.5,6.5,7.5,8.5,9.5,1,2,3,4,5,bait);
    if(check_export_memory(n,bait)!=bait+n) fail("C stationary memory result");
    floating=ExportFloatPair(n,3.25,6.5);
   }
   if(!pair.items || (pair.problem!=0)!=(n>0)) fail("C managed result lanes");
   if(wide.real!=49.5+n || wide.word!=bait+15+n) fail("C mixed GP/SSE result or incoming stack argument");
   if(floating.a!=3.25+n || floating.b!=6.5+2*n) fail("C two-SSE result lanes");
   value=ConsumeExportPair(pair.items,pair.problem,n>0 ? 8 : 0);
  } else
#endif
#ifndef LLVM_CONTROL
  if(moving) value=run_owned(n,bait,mode,owned_string_address); else
#endif
  value=RunOwned(n,bait,mode,owned_string_address);
#ifdef OWNED_BORROW_CONTROL
  if(mode==3) {
   uint64_t aliased;
#ifndef LLVM_CONTROL
   if(moving) { limit=moving_top-2048; aliased=run_borrowed_alias(n+OWNED_BORROW_DEPTH,bait); } else
#endif
   aliased=check_borrowed_alias(n+OWNED_BORROW_DEPTH,bait);
   if(aliased!=bait+14*(n+OWNED_BORROW_DEPTH+1)) fail("borrowed C alias result");
  }
#endif
  if(owned_argv_calls!=(mode==11 ? n+1 : 0) || owned_argv_sp) fail("argv provider call/return contract");
  uint64_t wanted=0;
  if(mode==3 || mode==4 || mode==19) wanted=(uint64_t)n*(n+1)/2+n+1;
  else if(mode==25) wanted=n+1;
  else if(mode==20 || mode==21) wanted=1;
  else if(mode>=22) wanted=8;
  else if(mode==6) wanted=n+1;
  else if(mode>=12) wanted=(uint64_t)(n+1)*(compare<0 ? 35 : compare>0 ? 44 : 26);
  else if(mode==11) wanted=(uint64_t)(n+1)*args;
  else if(mode>=9) wanted=8;
  else if(mode>=5) wanted=1;
  else for(unsigned i=n;i>0;--i) wanted=wanted*17+i;
  if(value!=wanted || OwnedDeaths()!=nodes || OwnedMismatch() || owned_nodes!=nodes || owned_count!=owned_freed || owned_coro[OWNED_CLEANUP_OFFSET/8] || owned_exec[OWNED_ROOT_OFFSET/8]) {
   fprintf(stderr,"owned mode=%u depth=%u moving=%u value=%llu expected=%llu deaths=%lld/%u mismatch=%lld allocations=%u/%u roots=%llu\n",mode,n,moving,(unsigned long long)value,(unsigned long long)wanted,(long long)OwnedDeaths(),nodes,(long long)OwnedMismatch(),owned_freed,owned_count,(unsigned long long)owned_exec[OWNED_ROOT_OFFSET/8]);
   fail("owned recursion result, lifetime or cleanup registration");
  }
  #if OWNED_DIAGNOSTICS
  if(owned_stats[10]-destroys!=nodes+owned_callbacks+owned_boxes
#ifdef OWNED_NUMERIC_CONTROL
     +owned_format_specs
#endif
     ) {
   fprintf(stderr,"class stats delta=%llu nodes=%u callbacks=%u boxes=%u\n",(unsigned long long)(owned_stats[10]-destroys),nodes,owned_callbacks,owned_boxes);
#ifdef OWNED_NUMERIC_CONTROL
   fprintf(stderr,"formatter specs=%u depth=%u moving=%u\n",owned_format_specs,n,moving);
#endif
   fail("class destruction statistics");
  }
#endif
#ifdef OWNED_CALLABLE_CONTROL
#ifdef OWNED_OPEN_CALLABLE_CONTROL
  if(owned_callbacks!=(mode==9 ? 1u : 0u)) fail("open callable allocation/destruction count");
#else
  if(owned_callbacks!=(mode==9 ? n+3 : 0)) fail("callable allocation/destruction count");
#endif
#endif
#ifdef OWNED_ANY_CONTROL
  unsigned expected_unregistrations=0;
#ifdef LLVM_CONTROL
  expected_unregistrations=1;
#endif
  if(owned_boxes!=1 || owned_box_contexts!=1 || owned_box_unregistrations!=expected_unregistrations) fail("boxed allocation/destruction count");
#endif
#ifdef OWNED_BUFFER_CONTROL
  if(owned_buffers!=1) fail("affine buffer allocation/destruction count");
#endif
#ifdef OWNED_COLLECTION_CONTROL
  if(owned_maps!=3 || owned_sets!=2 || owned_map_contexts!=2 || owned_map_registrations!=2) fail("collection allocation/destruction count");
#endif
#ifdef OWNED_NUMERIC_CONTROL
  if(owned_format_specs!=2*n+1) fail("formatter allocation/destruction count");
#endif
  if(moving && n==160 && migrations<2) fail("missing owned stack migration");
  if(moving) {
   free(active); active=NULL; limit=0;
#ifdef OWNED_MIXED_CONTROL
   for(unsigned i=0;i<migrations;++i) free(owned_retired[i]);
#endif
  }
  for(unsigned i=0;i<owned_count;++i) { free(owned_blocks[i]); }
  owned_count=owned_freed=0;
 }
 owned_current=NULL;
#if defined(OWNED_OPEN_CALLABLE_CONTROL) && !defined(LLVM_CONTROL)
 open_contract_controls();
#endif
#if OWNED_DIAGNOSTICS
#ifdef OWNED_BUFFER_CONTROL
 /* Buffers have no reference count. LLVM retains the byte-list local once
    when returning it from bufferFreeze; native emission transfers it. */
 uint64_t expected_retains=0;
#ifdef LLVM_CONTROL
 expected_retains=sizeof depths/sizeof depths[0];
#endif
 if(owned_stats[8]!=expected_retains || owned_stats[9] || owned_stats[10]) fail("buffer/list reference counting statistics");
#elif defined(OWNED_COLLECTION_CONTROL)
 /* Containers use specialised release paths; their boxed payload exercises
    the generic release/destruction counters as well. */
 if(!owned_stats[9] || !owned_stats[10]) fail("missing boxed collection diagnostic path");
#else
 if(!owned_stats[9] || !owned_stats[10]) fail("missing native diagnostic provider path");
#endif
#endif
#if defined(OWNED_ANY_CONTROL) && !defined(OWNED_COLLECTION_CONTROL)
 puts("boxed cleanup: owned/borrowed recursion, payload lifetime, native providers and moving stacks pass");
#elif defined(OWNED_BUFFER_CONTROL)
 puts("affine buffer cleanup: recursive moves/borrows, freeze/reuse, native providers and moving stacks pass");
#elif defined(OWNED_COLLECTION_CONTROL)
 puts("collection cleanup: recursive maps/sets, owned values, scalar bits, native providers and moving stacks pass");
#else
 puts("owned cleanup: recursive classes/lists/strings, shared children, owned arguments/results, heap locals, native providers and moving stacks pass");
#endif
}

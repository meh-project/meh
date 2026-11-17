struct output_embedded_entry {
 int32_t refs;uintptr_t path,data;int64_t size,codec;uint64_t checksum;uintptr_t decoded;int64_t state;
};
struct output_embedded_list { int32_t refs;int64_t length,capacity;struct output_embedded_entry **items; };
struct output_embedded_result { uintptr_t data,problem; };
extern uint64_t embedded_address(void) __asm__("mehfn.runtimeEmbeddedFilesAddress");
extern void embedded_reset(void) __asm__("mehfn.runtimeEmbedShutdown");
extern void embedded_register(uint64_t,int64_t,uint64_t,int64_t,int64_t,int64_t,uint64_t) __asm__("mehfn.embedRegister");
extern struct output_embedded_result embedded_read(uint64_t) __asm__("mehfn.runtimeEmbedRead");
extern uint64_t EmbeddedAddress(int64_t) __asm__(OUTPUT_PREFIX "EmbeddedAddress");
extern struct output_embedded_entry *EmbeddedHold(int64_t,struct output_string *) __asm__(OUTPUT_PREFIX "EmbeddedHold");
extern bool EmbeddedHas(int64_t,struct output_string *) __asm__(OUTPUT_PREFIX "EmbeddedHas");
extern void EmbeddedDrop(struct output_embedded_entry *) __asm__(OUTPUT_PREFIX "EmbeddedDrop");
static __attribute__((noinline)) uint64_t embedded_direct(void) {
 void *volatile frame=__builtin_frame_address(0);(void)frame;
 unsigned before=migrations;
 if(limit) limit=(uintptr_t)__builtin_frame_address(0);
 uint64_t address=embedded_address();
 if(limit && migrations==before) fail("embedded query did not grow its stack");
 return address;
}
static void embedded_registry_check(int64_t length) {
 void *volatile frame=__builtin_frame_address(0);(void)frame;
 struct output_embedded_list *registry=(void *)(uintptr_t)EmbeddedAddress(40);
 if((uintptr_t)registry!=embedded_direct()) fail("embedded readers disagree on provider state");
 if(length<0) { if(registry) fail("embedded registry reset");return; }
 if(!registry || registry->refs!=1 || registry->length!=length || registry->capacity<length) fail("embedded borrowed handle retained or stale");
}
void output_embedded(void) {
 void *volatile frame=__builtin_frame_address(0);(void)frame;
 static const char first[]="assets/first",second[]="assets/second",payload[]="hello";
 embedded_reset();embedded_registry_check(-1);
 embedded_register((uintptr_t)first,sizeof first-1,(uintptr_t)payload,5,5,0,UINT64_C(0x3610a686));
 embedded_registry_check(1);
 struct output_string *key=string_new((uintptr_t)first,sizeof first-1);
 string_retain((uintptr_t)key);
 struct output_embedded_entry *entry=EmbeddedHold(40,key);
 if(!entry || entry->refs!=2 || entry->size!=5 || entry->codec || entry->checksum!=UINT64_C(0x3610a686) || entry->state) fail("embedded owned entry");
 embedded_register((uintptr_t)second,sizeof second-1,(uintptr_t)payload,5,5,0,UINT64_C(0x3610a686));
 embedded_registry_check(2);string_retain((uintptr_t)key);
 if(!EmbeddedHas(40,key) || entry->refs!=2) fail("embedded imported lookup or temporary cleanup");
 string_retain((uintptr_t)key);
 struct output_embedded_result result=embedded_read((uintptr_t)key);
 struct output_bytes *bytes=(void *)result.data;
 if(result.problem || !bytes || bytes->refs!=1 || bytes->length!=5 || memcmp(bytes->items,payload,5) || entry->state!=1 || !entry->decoded) fail("embedded decoder did not share registry state");
 embedded_registry_check(2);embedded_reset();embedded_registry_check(-1);
 if(entry->refs!=1 || !entry->decoded) fail("embedded retained entry did not survive reset");
 struct output_string *path=(void *)entry->path;
 if(path->length!=(int64_t)sizeof first-1 || memcmp(path->data,first,sizeof first-1)) fail("embedded retained path");
 EmbeddedDrop(entry);
 if(bytes->refs!=1 || memcmp(bytes->items,payload,5)) fail("embedded decoded copy lifetime");
 bytes_release((uintptr_t)bytes);
 embedded_register((uintptr_t)second,sizeof second-1,(uintptr_t)payload,5,5,0,UINT64_C(0x3610a686));
 embedded_registry_check(1);string_retain((uintptr_t)key);
 if(EmbeddedHas(40,key)) fail("embedded reader retained a replaced registry");
 string_release((uintptr_t)key);embedded_reset();embedded_registry_check(-1);
}

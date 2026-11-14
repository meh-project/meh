struct embedded_entry {
  int32_t references;
  uintptr_t path,data;
  int64_t size,codec;
  uint64_t checksum;
  uintptr_t decoded;
  int64_t state;
};
struct embedded_result { uintptr_t value,problem; };
#define EMBEDDED_DECL(prefix,symbol) \
extern struct embedded_entry *prefix##Find(uintptr_t) __asm__(symbol "EmbeddedFind"); \
extern _Bool prefix##Exists(uintptr_t) __asm__(symbol "EmbeddedExists"); \
extern _Bool prefix##Directory(uintptr_t) __asm__(symbol "EmbeddedDirectory"); \
extern struct embedded_result prefix##Entries(uintptr_t) __asm__(symbol "EmbeddedEntries"); \
extern void prefix##Drop(struct embedded_entry *) __asm__(symbol "EmbeddedEntryDrop")
EMBEDDED_DECL(native_embedded,"formatprobe.");
EMBEDDED_DECL(reference_embedded,"mehfn.");
extern void embedded_register(uintptr_t,int64_t,uintptr_t,int64_t,int64_t,int64_t,uint64_t) __asm__("mehfn.embedRegister");
extern void embedded_reset(void) __asm__("mehfn.runtimeEmbedShutdown");
extern void embedded_bytes_drop(uintptr_t) __asm__("mehfn.bytesRelease");
extern uintptr_t embedded_registry(void) __asm__("mehfn.runtimeEmbeddedFilesAddress");
extern struct embedded_result embedded_sdk_read(uintptr_t) __asm__("mehfn.runtimeEmbedRead");
struct embedded_api {
  struct embedded_entry *(*find)(uintptr_t);
  _Bool (*exists)(uintptr_t),(*directory)(uintptr_t);
  struct embedded_result (*entries)(uintptr_t);
  void (*drop)(struct embedded_entry *);
};
#define EMBEDDED_API(prefix) {prefix##Find,prefix##Exists,prefix##Directory,prefix##Entries,prefix##Drop}
static void embedded_text(uintptr_t value,const char *expected) {
  const struct metadata_text *text=(const void *)value;
  if (!text || text->references!=1 || text->length!=strlen(expected) || memcmp(text->data,expected,text->length)) abort();
}
static void embedded_controls(void) {
  const struct embedded_api apis[]={EMBEDDED_API(native_embedded),EMBEDDED_API(reference_embedded)};
  for (unsigned i=0;i<2;++i) {
    const struct embedded_api *api=&apis[i];
    embedded_reset();
    static const char path[]="assets/first", nested[]="assets/nested/second", bytes[]="hello";
    embedded_register((uintptr_t)path,sizeof path-1,(uintptr_t)bytes,sizeof bytes-1,sizeof bytes-1,0,UINT64_C(0x3610a686));
    embedded_register((uintptr_t)nested,sizeof nested-1,(uintptr_t)bytes,sizeof bytes-1,sizeof bytes-1,0,UINT64_C(0x3610a686));
    const char *names[]={path,"assets","absent",""};
    uintptr_t keys[4]; for (unsigned k=0;k<4;++k) keys[k]=environment_string((uintptr_t)names[k]);
    struct embedded_entry *entry=api->find(keys[0]);
    if (!entry || entry->references!=2 || entry->size!=5 || entry->codec || entry->checksum!=UINT64_C(0x3610a686) || entry->state) abort();
    embedded_text(entry->path,path);
    if (!api->exists(keys[0]) || api->exists(keys[2]) || !api->directory(keys[1]) || !api->directory(keys[3]) || api->directory(keys[0]) || api->directory(keys[2]) || api->find(keys[2])) abort();
    if (entry->references!=2 || *(const int32_t *)embedded_registry()!=1) abort();
    struct embedded_result result=api->entries(keys[1]);
    const struct environment_list *list=(const void *)result.value;
    if (result.problem || !list || list->references!=1 || list->length!=2) abort();
    embedded_text(list->data[0],"first"); embedded_text(list->data[1],"nested");
    environment_list_release(result.value,(uintptr_t)environment_drop);
    result=api->entries(keys[2]);
    list=(const void *)result.value;
    if (!result.problem || !list || list->references!=1 || list->length) abort();
    environment_list_release(result.value,(uintptr_t)environment_drop); environment_drop(result.problem);
    /* The actual SDK decoder updates the same retained registry entry. */
    result=embedded_sdk_read(environment_string((uintptr_t)path));
    const struct environment_list *data=(const void *)result.value;
    if (result.problem || !data || data->references!=1 || data->length!=5 || memcmp(data->data,bytes,5) || entry->state!=1 || !entry->decoded) abort();
    embedded_bytes_drop(result.value);
    embedded_reset();
    if (entry->references!=1 || api->exists(keys[0]) || api->directory(keys[1])) abort();
    embedded_text(entry->path,path); api->drop(entry);
    for (unsigned k=0;k<4;++k) environment_drop(keys[k]);
  }
}

struct buffer_node { uintptr_t data; int64_t length, capacity; };
extern uintptr_t buffer_alloc(uint64_t) __asm__("mehfn.runtimeRawAlloc");
extern void buffer_raw_free(uintptr_t) __asm__("mehfn.runtimeRawFree");
extern uintptr_t buffer_new(int64_t) __asm__("mehfn.bufferNew");
extern void buffer_bytes_free(uintptr_t) __asm__("mehfn.bytesRelease");
extern void buffer_free(uintptr_t) __asm__("mehfn.bufferFree");
extern void buffer_reserve(uintptr_t, int64_t) __asm__("mehfn.bufferReserve");
#define BUFFER_ENTRY(prefix, label) \
  extern int64_t label##_field_checks(void) __asm__(prefix "BufferFieldChecks"); \
  extern int64_t label##_field_length(void) __asm__(prefix "BufferFieldTemporaryLength"); \
  extern uintptr_t label##_field_temporary(void) __asm__(prefix "BufferFieldTemporary"); \
  extern int64_t label##_controls(void) __asm__(prefix "BufferControls"); \
  extern void label##_release(int64_t) __asm__(prefix "BufferRelease"); \
  extern void label##_deferred(int64_t) __asm__(prefix "BufferDeferred"); \
  extern uintptr_t label##_make(int64_t) __asm__(prefix "BufferMake"); \
  extern int64_t label##_borrow(uintptr_t) __asm__(prefix "BufferBorrow"); \
  extern void label##_take(uintptr_t) __asm__(prefix "BufferTake")
BUFFER_ENTRY("formatprobe.", native_buffer);
BUFFER_ENTRY("mehfn.", reference_buffer);
extern uintptr_t reference_buffer_owner(int64_t) __asm__("mehfn.bufferFieldOwner");
extern int64_t reference_buffer_manual(uintptr_t) __asm__("mehfn.BufferManualField");
extern void reference_buffer_owner_drop(uintptr_t) __asm__("mehfn.BufferFieldOwnerDrop");
static uintptr_t buffer_node_address, buffer_data_address;
static int64_t buffer_capacity;
void BufferRemember(uint64_t node, uint64_t data, int64_t capacity) {
  buffer_node_address = node;
  buffer_data_address = data;
  buffer_capacity = capacity;
}
void BufferFrozen(uint64_t node, uintptr_t values) {
  const struct buffer_node *buffer = (const void *)(uintptr_t)node;
  const uint64_t *list = (const void *)values;
  if (buffer->data || buffer->length || buffer->capacity || !list ||
      *(const int32_t *)list != 1 || list[1] != 4)
    abort();
}
uintptr_t BufferForeign(void) { return buffer_new(7); }
int64_t BufferForeignLength(uintptr_t value) {
  return ((const struct buffer_node *)value)->length;
}
static void buffer_released(void) {
  /* Different size classes keep the node and data checks independent.
     No allocating call may intervene before these production pool probes. */
  uintptr_t node = buffer_alloc(24);
  uintptr_t data = buffer_capacity > 0 ? buffer_alloc(buffer_capacity) : 0;
  if (node != buffer_node_address || data != buffer_data_address)
    abort();
  buffer_raw_free(data);
  buffer_raw_free(node);
}
static unsigned buffer_field_deaths;
static _Bool buffer_field_poison;
static uintptr_t buffer_field_replacement;
void BufferFieldFreed(void) {
  if(buffer_field_poison) {
    /* Reuse live storage through the allocator, never by touching a freed
       pointer. An early destructor makes len() observe this replacement. */
    buffer_field_replacement=buffer_alloc(24);
    if(buffer_field_replacement!=buffer_node_address) abort();
    struct buffer_node *node=(void *)buffer_field_replacement;
    node->data=0; node->length=99; node->capacity=0;
  } else buffer_released();
  ++buffer_field_deaths;
}

static void buffer_controls(void) {

  const struct {
    int64_t (*controls)(void), (*field_checks)(void), (*field_length)(void);
    uintptr_t (*field_temporary)(void);
    void (*release)(int64_t), (*deferred)(int64_t);
    uintptr_t (*make)(int64_t);
    int64_t (*borrow)(uintptr_t);
    void (*take)(uintptr_t);
  } implementations[] = {
      {native_buffer_controls, native_buffer_field_checks, native_buffer_field_length, native_buffer_field_temporary, native_buffer_release, native_buffer_deferred,
       native_buffer_make, native_buffer_borrow, native_buffer_take},
      {reference_buffer_controls, reference_buffer_field_checks, reference_buffer_field_length, reference_buffer_field_temporary, reference_buffer_release, reference_buffer_deferred,
       reference_buffer_make, reference_buffer_borrow, reference_buffer_take}};
  const int64_t capacities[] = {0, -1, 7, 257};
  uintptr_t manual_owner=reference_buffer_owner(7);
  if(*(const int32_t *)manual_owner!=1 || reference_buffer_manual(manual_owner)!=7 ||
     *(const int32_t *)manual_owner!=1) abort();
  unsigned manual_deaths=buffer_field_deaths;
  reference_buffer_owner_drop(manual_owner);
  if(buffer_field_deaths!=manual_deaths+1) abort();

  for (unsigned i = 0; i < sizeof implementations / sizeof implementations[0]; ++i) {
    int64_t result = implementations[i].controls();
    if (result) {
      fprintf(stderr, "buffer control %u failed: %lld\n", i, (long long)result);
      abort();
    }
    for (unsigned j = 0; j < sizeof capacities / sizeof capacities[0]; ++j) {
      implementations[i].release(capacities[j]); buffer_released();
      implementations[i].deferred(capacities[j]); buffer_released();
    }
    unsigned deaths=buffer_field_deaths;
    result=implementations[i].field_checks();
    if(result || buffer_field_deaths!=deaths+1) {
      fprintf(stderr,"buffer field control %u failed: %lld deaths %u\n",i,(long long)result,buffer_field_deaths-deaths); abort();
    }
    buffer_field_poison=1;
    result=implementations[i].field_length();
    buffer_field_poison=0;
    buffer_raw_free(buffer_field_replacement); buffer_field_replacement=0;
    if(result!=0 || buffer_field_deaths!=deaths+2) {
      fprintf(stderr,"buffer receiver lifetime %u failed: length %lld deaths %u\n",i,(long long)result,buffer_field_deaths-deaths); abort();
    }
    uintptr_t frozen=implementations[i].field_temporary();

    if(buffer_field_deaths!=deaths+3 || !frozen || ((uint64_t *)frozen)[1]!=0) { fprintf(stderr,"buffer temporary control %u failed: deaths %u\n",i,buffer_field_deaths-deaths); abort(); }
    buffer_bytes_free(frozen);
    uintptr_t value = implementations[i].make(7);

    const struct buffer_node *node = (const void *)value;
    if (node->length || node->capacity != 7 || !node->data ||
        implementations[i].borrow(value) != 1 || node->length != 1 ||
        *(const unsigned char *)node->data != 65)
      abort();
    buffer_reserve(value, 8);
    if (node->length != 1 || node->capacity != 14 ||
        *(const unsigned char *)node->data != 65)
      abort();
    BufferRemember(value, node->data, node->capacity);
    implementations[i].take(value); buffer_released();
    buffer_free(0);
  }
}

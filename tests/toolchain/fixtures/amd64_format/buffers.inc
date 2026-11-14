struct buffer_node { uintptr_t data; int64_t length, capacity; };
extern uintptr_t buffer_alloc(uint64_t) __asm__("mehfn.runtimeRawAlloc");
extern void buffer_raw_free(uintptr_t) __asm__("mehfn.runtimeRawFree");
extern uintptr_t buffer_new(int64_t) __asm__("mehfn.bufferNew");
extern void buffer_free(uintptr_t) __asm__("mehfn.bufferFree");
extern void buffer_reserve(uintptr_t, int64_t) __asm__("mehfn.bufferReserve");
#define BUFFER_ENTRY(prefix, label) \
  extern int64_t label##_controls(void) __asm__(prefix "BufferControls"); \
  extern void label##_release(int64_t) __asm__(prefix "BufferRelease"); \
  extern void label##_deferred(int64_t) __asm__(prefix "BufferDeferred"); \
  extern uintptr_t label##_make(int64_t) __asm__(prefix "BufferMake"); \
  extern int64_t label##_borrow(uintptr_t) __asm__(prefix "BufferBorrow"); \
  extern void label##_take(uintptr_t) __asm__(prefix "BufferTake")
BUFFER_ENTRY("formatprobe.", native_buffer);
BUFFER_ENTRY("mehfn.", reference_buffer);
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
static void buffer_controls(void) {
  const struct {
    int64_t (*controls)(void);
    void (*release)(int64_t), (*deferred)(int64_t);
    uintptr_t (*make)(int64_t);
    int64_t (*borrow)(uintptr_t);
    void (*take)(uintptr_t);
  } implementations[] = {
      {native_buffer_controls, native_buffer_release, native_buffer_deferred,
       native_buffer_make, native_buffer_borrow, native_buffer_take},
      {reference_buffer_controls, reference_buffer_release, reference_buffer_deferred,
       reference_buffer_make, reference_buffer_borrow, reference_buffer_take}};
  const int64_t capacities[] = {0, -1, 7, 257};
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

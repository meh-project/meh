extern struct scalar_list *LiteralNumbers(int64_t) __asm__("strings.LiteralNumbers");
static void literal_number_controls(void) {
  const struct { int64_t length, capacity; unsigned allocations, bytes; } cases[] = {
      {0,0,1,32}, {1,4,2,64}, {2,4,2,64}, {5,8,3,128}};
  for (unsigned i = 0; i < sizeof cases / sizeof cases[0]; ++i) {
    unsigned allocated = count, released = freed;
    struct scalar_list *value = LiteralNumbers(i);
    if (!value || value->refs != 1 || value->length != cases[i].length ||
        value->capacity != cases[i].capacity)
      fail("list literal capacity/owned result ABI");
    for (int64_t j = 0; j < value->length; ++j)
      if (value->items[j] != (uint64_t)j + 1)
        fail("list literal element values/order");
    list_release((uintptr_t)value, 0);
    size_t bytes = 0;
    for (unsigned j = allocated; j < count; ++j)
      bytes += sizes[j];
    if (count - allocated != cases[i].allocations ||
        freed - released != cases[i].allocations || bytes != cases[i].bytes)
      fail("list literal allocation/growth parity");
  }
}

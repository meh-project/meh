/* Appended after lists.inc; conversions copy payloads without adopting inputs.
 */
uintptr_t str_bytes(uintptr_t address) __asm__("mehfn.strBytes");
uintptr_t str_bytes(uintptr_t address) {
  const struct text *source = (const void *)address;
  size_t length = source ? (size_t)source->length : 0;
  struct byte_list *result = (void *)bytes_new((int64_t)length);
  if (length)
    memcpy(result->items, source->data, length);
  CLOBBER();
  return (uintptr_t)result;
}
uintptr_t str_from_bytes(uintptr_t address, int64_t start,
                         int64_t length) __asm__("mehfn.strFromBytes");
uintptr_t str_from_bytes(uintptr_t address, int64_t start, int64_t length) {
  const struct byte_list *source = (const void *)address;
  if (!source || start < 0 || length <= 0 || start >= source->length)
    return make(NULL, 0, NULL, 0);
  if (length > source->length - start)
    length = source->length - start;
  uintptr_t result = make(source->items + start, (size_t)length, NULL, 0);
  CLOBBER();
  return result;
}
extern struct byte_list *NewBytes(int64_t) __asm__("strings.NewBytes");
extern struct byte_list *
StringBytes(struct text *) __asm__("strings.StringBytes");
extern struct text *
BytesString(struct byte_list *) __asm__("strings.BytesString");
extern struct text *
BytesRangeString(struct byte_list *, int64_t,
                 int64_t) __asm__("strings.BytesRangeString");
static void byte_string_controls(void) {
  const unsigned char binary[] = {0, 65, 255};
  struct text *text = (void *)make(binary, sizeof binary, NULL, 0);
  unsigned allocated = count;
  struct byte_list *buffer = StringBytes(text);
  if (count != allocated + 3 || text->refs != 1 || buffer->refs != 1 ||
      buffer->length != 3 || buffer->capacity != 3 ||
      buffer->storage->refs != 1 || buffer->view ||
      memcmp(buffer->items, binary, sizeof binary))
    fail("string bytes C ABI/allocation");
  buffer->items[1] = 66;
  if (text->data[1] != 65)
    fail("string bytes independence");
  allocated = count;
  struct text *copy = BytesString(buffer);
  const unsigned char changed[] = {0, 66, 255};
  if (count != allocated + 2 || copy->refs != 1 || buffer->refs != 1 ||
      copy->length != 3 || memcmp(copy->data, changed, sizeof changed))
    fail("bytes string C ABI/allocation");
  buffer->items[1] = 67;
  if (copy->data[1] != 66)
    fail("bytes string independence");
  str_release((uintptr_t)copy);
  allocated = count;
  copy = BytesRangeString(buffer, 1, INT64_MAX);
  if (count != allocated + 2 || copy->refs != 1 || buffer->refs != 1 ||
      copy->length != 2 || copy->data[0] != 67 || copy->data[1] != 255)
    fail("bytes string range C ABI/allocation");
  str_release((uintptr_t)copy);
  bytes_release((uintptr_t)buffer);
  str_release((uintptr_t)text);
  allocated = count;
  buffer = StringBytes(NULL);
  if (count != allocated + 3 || buffer->length || buffer->capacity ||
      buffer->refs != 1)
    fail("nil string bytes C ABI/allocation");
  bytes_release((uintptr_t)buffer);
  allocated = count;
  copy = BytesString(NULL);
  if (count != allocated + 2 || copy->length || copy->refs != 1)
    fail("nil bytes string C ABI/allocation");
  str_release((uintptr_t)copy);
  allocated = count;
  buffer = NewBytes(3);
  if (count != allocated + 3 || buffer->length != 3 || buffer->capacity != 3 ||
      buffer->items[0] || buffer->items[1] || buffer->items[2])
    fail("byte constructor C ABI/allocation");
  bytes_release((uintptr_t)buffer);
}

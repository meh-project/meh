/* Appended after byte_strings.inc; direct scalar C controls. */
extern int32_t RuneValue(int64_t) __asm__("strings.RuneValue");
extern uint64_t ConstantUnsigned(int64_t) __asm__("strings.ConstantUnsigned");
extern int64_t ConstantSigned(void) __asm__("strings.ConstantSigned");
extern double ConstantFloat(int64_t) __asm__("strings.ConstantFloat");
extern bool ConstantBoolean(int64_t) __asm__("strings.ConstantBoolean");
static void scalar_constant_controls(void) {
  const bool values[] = {true,  false, false, true, true, true,  false, true,
                         false, true,  false, true, true, false, true};
  for (unsigned i = 0; i < sizeof values / sizeof values[0]; ++i) {
    unsigned allocated = count, released = freed;
    bool actual = ConstantBoolean((int64_t)i);
    if (actual != values[i] || count != allocated || freed != released) {
      fprintf(stderr, "ConstantBoolean(%u)=%d, expected %d; allocations=%u\n",
              i, actual, values[i], count - allocated);
      fail("boolean constant ABI/value/allocation");
    }
  }
  unsigned allocated = count, released = freed;
  if (!ConstantBoolean(15) || count != allocated + 2 || freed != released + 2)
    fail("ordinary string expression allocation");
  const int32_t runes[] = {65, 233, 128578, 10, 92, 27, 233};
  for (unsigned i = 0; i < sizeof runes / sizeof runes[0]; ++i) {
    int32_t actual = RuneValue((int64_t)i);
    if (actual != runes[i]) {
      fprintf(stderr, "RuneValue(%u)=%" PRId32 ", expected %" PRId32 "\n", i,
              actual, runes[i]);
      fail("rune C result");
    }
  }
  const uint64_t unsigned_values[] = {UINT64_C(0x7fffffffffffffff),
                                      1,
                                      1,
                                      1,
                                      UINT64_C(0x7fffffffffffffff),
                                      UINT64_C(0x7fffffffffffffff),
                                      UINT64_C(0x7fffffffffffffff)};
  for (unsigned i = 0; i < sizeof unsigned_values / sizeof unsigned_values[0];
       ++i) {
    uint64_t actual = ConstantUnsigned((int64_t)i);
    if (actual != unsigned_values[i]) {
      fprintf(stderr,
              "ConstantUnsigned(%u)=%" PRIu64 ", expected %" PRIu64 "\n", i,
              actual, unsigned_values[i]);
      fail("scalar constant unsigned operations");
    }
  }
  if (ConstantSigned() != -1)
    fail("scalar constant signed width");
  const uint64_t floats[] = {UINT64_C(0x3fb999999999999a),
                             UINT64_C(0x3fb99999a0000000),
                             UINT64_C(0x8000000000000000), 1, 0};
  for (unsigned i = 0; i < sizeof floats / sizeof floats[0]; ++i) {
    double value = ConstantFloat((int64_t)i);
    uint64_t bits;
    memcpy(&bits, &value, sizeof bits);
    if (bits != floats[i])
      fail("scalar constant float bits");
  }
}

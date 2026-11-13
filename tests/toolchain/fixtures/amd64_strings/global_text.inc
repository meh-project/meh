extern struct text *GlobalTextGet(void) __asm__("strings.GlobalTextGet");
extern void GlobalTextSet(struct text *) __asm__("strings.GlobalTextSet");
extern struct text *GlobalErrorGet(void) __asm__("strings.GlobalErrorGet");
extern void GlobalErrorSet(struct text *) __asm__("strings.GlobalErrorSet");
extern struct text *GlobalStaticGet(void) __asm__("strings.GlobalStaticGet");
extern uint64_t GlobalTextValues(void) __asm__("strings.GlobalTextValues");
static uintptr_t text_global_watched;
static struct text *text_global_expected;
static void text_global_release(uintptr_t p) {
  if (!text_global_watched || p != text_global_watched)
    return;
  text_global_watched = 0;
  struct text *current = GlobalTextGet();
  if (current != text_global_expected)
    fail("string global publication before release");
  str_release((uintptr_t)current);
}
static void global_text_controls(void) {
  struct text *empty = GlobalTextGet(), *literal = GlobalStaticGet();
  if (!empty || empty->refs != INT32_MAX || empty->length)
    fail("default string global");
  if (literal->refs != INT32_MAX || literal->length != 11 ||
      memcmp(literal->data, "static\ntext", 11)) {
    fprintf(stderr, "static string: refs=%d length=%llu\n", literal->refs,
            (unsigned long long)literal->length);
    fail("static string global");
  }
  if (GlobalErrorGet())
    fail("default error global");
  str_release((uintptr_t)empty);
  str_release((uintptr_t)literal);
  struct text *old = (void *)make((const unsigned char *)"old", 3, NULL, 0),
              *next = (void *)make((const unsigned char *)"ne\0xt", 5, NULL, 0);
  GlobalTextSet(old);
  unsigned old_index = index_of((uintptr_t)old);
  if (old->refs != 2)
    fail("string global borrowed assignment");
  str_release((uintptr_t)old);
  text_global_watched = (uintptr_t)old;
  text_global_expected = next;
  GlobalTextSet(next);
  if (text_global_watched || live[old_index] || next->refs != 2)
    fail("string global replacement lifetime");
  struct text *view = GlobalTextGet();
  if (view != next || next->refs != 3 || view->length != 5 ||
      memcmp(view->data, "ne\0xt", 5))
    fail("string global exported result");
  str_release((uintptr_t)view);
  GlobalErrorSet(next);
  if (next->refs != 3)
    fail("error global borrowed assignment");
  view = GlobalErrorGet();
  if (view != next || next->refs != 4)
    fail("error global exported result");
  str_release((uintptr_t)view);
  GlobalErrorSet(NULL);
  GlobalTextSet(empty);
  if (next->refs != 1 || GlobalErrorGet())
    fail("string/error global clearing");
  str_release((uintptr_t)next);
  unsigned before = concats;
  uint64_t result = GlobalTextValues();
  if (result) {
    fprintf(stderr, "global texts: %llu\n", (unsigned long long)result);
    fail("string/error global semantics");
  }
  if (concats != before + 5)
    fail("string global concatenation allocation parity");
}

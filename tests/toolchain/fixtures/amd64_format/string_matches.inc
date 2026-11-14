const char *ScalarMatchText(void) { return "chosen"; }
static unsigned string_nil_calls;
const char *StringNilText(void) { ++string_nil_calls; return "chosen"; }
void ScalarMatchObserve(uint64_t value,int64_t refs) {
  scalar_match_expect("string reference count",value ? *(const int32_t *)(uintptr_t)value : -1,refs);
}
#define STRING_MATCH_DECL(prefix, symbol) \
extern int64_t prefix##Select(uintptr_t) __asm__(symbol "StringMatchSelect"); \
extern int64_t prefix##Default(uintptr_t) __asm__(symbol "StringMatchDefault"); \
extern int64_t prefix##Early(void) __asm__(symbol "StringMatchEarly"); \
extern int64_t prefix##Transfers(void) __asm__(symbol "StringMatchTransfers"); \
extern int64_t prefix##Ownership(void) __asm__(symbol "StringMatchOwnership"); \
extern _Bool prefix##Equal(uintptr_t) __asm__(symbol "StringNilEqual"); \
extern _Bool prefix##NotEqual(uintptr_t) __asm__(symbol "StringNilNotEqual"); \
extern _Bool prefix##EqualLeft(uintptr_t) __asm__(symbol "NilStringEqual"); \
extern _Bool prefix##NotEqualLeft(uintptr_t) __asm__(symbol "NilStringNotEqual"); \
extern int64_t prefix##NilOwned(void) __asm__(symbol "StringNilOwned")
STRING_MATCH_DECL(native_string_match,"formatprobe.");
STRING_MATCH_DECL(reference_string_match,"mehfn.");
#undef STRING_MATCH_DECL
static void string_matches_controls(void) {
  const struct { const char *text; int64_t selected, fallback; } cases[] = {
      {"yes",1,1},{"oui",1,0},{"µ",2,0},{"",4,0},{"other",4,0},{NULL,3,0}};
  int64_t (*selects[])(uintptr_t)={native_string_matchSelect,reference_string_matchSelect};
  int64_t (*defaults[])(uintptr_t)={native_string_matchDefault,reference_string_matchDefault};
  const struct {
    _Bool (*equal)(uintptr_t), (*not_equal)(uintptr_t);
    _Bool (*equal_left)(uintptr_t), (*not_equal_left)(uintptr_t);
    int64_t (*owned)(void);
  } nil_controls[] = {
      {native_string_matchEqual,native_string_matchNotEqual,
       native_string_matchEqualLeft,native_string_matchNotEqualLeft,native_string_matchNilOwned},
      {reference_string_matchEqual,reference_string_matchNotEqual,
       reference_string_matchEqualLeft,reference_string_matchNotEqualLeft,reference_string_matchNilOwned}};
  for (unsigned i=0; i<sizeof cases/sizeof cases[0]; ++i)
    for (unsigned j=0; j<sizeof selects/sizeof selects[0]; ++j) {
      scalar_match_expect(j ? "LLVM string selection" : "native string selection",selects[j](cases[i].text ? environment_string((uintptr_t)cases[i].text) : 0),cases[i].selected);
      scalar_match_expect(j ? "LLVM string leading default" : "native string leading default",defaults[j](cases[i].text ? environment_string((uintptr_t)cases[i].text) : 0),cases[i].fallback);
      uintptr_t value = cases[i].text ? environment_string((uintptr_t)cases[i].text) : 0;
      if (nil_controls[j].equal(value) != (cases[i].text == NULL)) abort();
      value = cases[i].text ? environment_string((uintptr_t)cases[i].text) : 0;
      if (nil_controls[j].not_equal(value) != (cases[i].text != NULL)) abort();
      value = cases[i].text ? environment_string((uintptr_t)cases[i].text) : 0;
      if (nil_controls[j].equal_left(value) != (cases[i].text == NULL)) abort();
      value = cases[i].text ? environment_string((uintptr_t)cases[i].text) : 0;
      if (nil_controls[j].not_equal_left(value) != (cases[i].text != NULL)) abort();
    }
  for (unsigned i=0; i<sizeof nil_controls/sizeof nil_controls[0]; ++i) {
    string_nil_calls=0;
    if (nil_controls[i].owned() || string_nil_calls!=4) abort();
  }
  scalar_match_expect("native string ownership",native_string_matchOwnership(),0);
  scalar_match_expect("LLVM string ownership",reference_string_matchOwnership(),0);
  scalar_match_expect("native string return",native_string_matchEarly(),0);
  scalar_match_expect("LLVM string return",reference_string_matchEarly(),0);
  scalar_match_expect("native string loop transfers",native_string_matchTransfers(),0);
  scalar_match_expect("LLVM string loop transfers",reference_string_matchTransfers(),0);
}

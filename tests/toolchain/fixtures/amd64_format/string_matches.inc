const char *ScalarMatchText(void) { return "chosen"; }
void ScalarMatchObserve(uint64_t value,int64_t refs) {
  scalar_match_expect("string reference count",value ? *(const int32_t *)(uintptr_t)value : -1,refs);
}
#define STRING_MATCH_DECL(prefix, symbol) \
extern int64_t prefix##Select(uintptr_t) __asm__(symbol "StringMatchSelect"); \
extern int64_t prefix##Default(uintptr_t) __asm__(symbol "StringMatchDefault"); \
extern int64_t prefix##Early(void) __asm__(symbol "StringMatchEarly"); \
extern int64_t prefix##Transfers(void) __asm__(symbol "StringMatchTransfers"); \
extern int64_t prefix##Ownership(void) __asm__(symbol "StringMatchOwnership")
STRING_MATCH_DECL(native_string_match,"formatprobe.");
STRING_MATCH_DECL(reference_string_match,"mehfn.");
#undef STRING_MATCH_DECL
static void string_matches_controls(void) {
  const struct { const char *text; int64_t selected, fallback; } cases[] = {
      {"yes",1,1},{"oui",1,0},{"µ",2,0},{"",4,0},{"other",4,0},{NULL,3,0}};
  int64_t (*selects[])(uintptr_t)={native_string_matchSelect,reference_string_matchSelect};
  int64_t (*defaults[])(uintptr_t)={native_string_matchDefault,reference_string_matchDefault};
  for (unsigned i=0; i<sizeof cases/sizeof cases[0]; ++i)
    for (unsigned j=0; j<sizeof selects/sizeof selects[0]; ++j) {
      scalar_match_expect(j ? "LLVM string selection" : "native string selection",selects[j](cases[i].text ? environment_string((uintptr_t)cases[i].text) : 0),cases[i].selected);
      scalar_match_expect(j ? "LLVM string leading default" : "native string leading default",defaults[j](cases[i].text ? environment_string((uintptr_t)cases[i].text) : 0),cases[i].fallback);
    }
  scalar_match_expect("native string ownership",native_string_matchOwnership(),0);
  scalar_match_expect("LLVM string ownership",reference_string_matchOwnership(),0);
  scalar_match_expect("native string return",native_string_matchEarly(),0);
  scalar_match_expect("LLVM string return",reference_string_matchEarly(),0);
  scalar_match_expect("native string loop transfers",native_string_matchTransfers(),0);
  scalar_match_expect("LLVM string loop transfers",reference_string_matchTransfers(),0);
}

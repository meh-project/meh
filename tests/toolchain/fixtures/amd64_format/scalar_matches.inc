#include <math.h>
#include <stdio.h>
static void scalar_match_expect(const char *label,int64_t actual,int64_t expected) {
  if (actual!=expected) {
    fprintf(stderr,"scalar match %s: got %lld, expected %lld\n",label,(long long)actual,(long long)expected);
    abort();
  }
}
#ifndef SCALAR_MATCH_PREFIX
#define SCALAR_MATCH_PREFIX "formatprobe."
#endif
#define SCALAR_MATCH_DECL(prefix, symbol) \
extern int64_t prefix##Int(int64_t) __asm__(symbol "ScalarMatchInt"); \
extern int64_t prefix##UInt(uint64_t) __asm__(symbol "ScalarMatchUInt"); \
extern int64_t prefix##Float(double,double) __asm__(symbol "ScalarMatchFloat"); \
extern int64_t prefix##Mixed(double,int64_t) __asm__(symbol "ScalarMatchMixed"); \
extern int64_t prefix##Reverse(int64_t,double) __asm__(symbol "ScalarMatchReverse"); \
extern int64_t prefix##MixedU(double,uint64_t) __asm__(symbol "ScalarMatchMixedU"); \
extern int64_t prefix##Bool(_Bool) __asm__(symbol "ScalarMatchBool"); \
extern int64_t prefix##Default(int64_t) __asm__(symbol "ScalarMatchDefault"); \
extern int64_t prefix##Checks(void) __asm__(symbol "ScalarMatchChecks")
SCALAR_MATCH_DECL(native_match, SCALAR_MATCH_PREFIX);
#ifndef SCALAR_MATCH_SINGLE
SCALAR_MATCH_DECL(reference_match, "mehfn.");
#endif
#undef SCALAR_MATCH_DECL
static void scalar_matches_controls(void) {
  const int64_t integers[] = {INT64_MIN,-8,-7,0,7,8,INT64_MAX};
  for (unsigned i=0; i<sizeof integers/sizeof integers[0]; ++i) {
    int64_t value=integers[i], expected=(value==-7 || value==0) ? 11 : value==7 ? 12 : 13;
    scalar_match_expect("native integer",native_matchInt(value),expected);
    scalar_match_expect("native leading default",native_matchDefault(value),value==7 ? 42 : 41);
#ifndef SCALAR_MATCH_SINGLE
    scalar_match_expect("LLVM integer",reference_matchInt(value),expected);
    scalar_match_expect("LLVM leading default",reference_matchDefault(value),value==7 ? 42 : 41);
#endif
  }
  const uint64_t unsigneds[] = {0,1,UINT64_C(0x8000000000000000),UINT64_MAX};
  for (unsigned i=0; i<sizeof unsigneds/sizeof unsigneds[0]; ++i) {
    uint64_t value=unsigneds[i]; int64_t expected=value==0 ? 21 : value==UINT64_MAX ? 22 : 23;
    scalar_match_expect("native unsigned",native_matchUInt(value),expected);
#ifndef SCALAR_MATCH_SINGLE
    scalar_match_expect("LLVM unsigned",reference_matchUInt(value),expected);
#endif
  }
  const double floats[] = {0.0,-0.0,1.25,-3.5,INFINITY,-INFINITY,NAN};
  for (unsigned i=0; i<sizeof floats/sizeof floats[0]; ++i)
    for (unsigned j=0; j<sizeof floats/sizeof floats[0]; ++j) {
      int64_t expected=floats[i]==floats[j];
      scalar_match_expect("native floating",native_matchFloat(floats[i],floats[j]),expected);
#ifndef SCALAR_MATCH_SINGLE
      scalar_match_expect("LLVM floating",reference_matchFloat(floats[i],floats[j]),expected);
#endif
    }
  const int64_t patterns[] = {-1,0,1,INT64_C(9007199254740993)};
  for (unsigned i=0; i<sizeof patterns/sizeof patterns[0]; ++i) {
    int64_t value=patterns[i]; double rounded=(double)value;
    scalar_match_expect("native mixed",native_matchMixed(rounded,value),1);
    scalar_match_expect("native reverse mixed",native_matchReverse(value,rounded),1);
#ifndef SCALAR_MATCH_SINGLE
    scalar_match_expect("LLVM mixed",reference_matchMixed(rounded,value),1);
    scalar_match_expect("LLVM reverse mixed",reference_matchReverse(value,rounded),1);
#endif
  }
  scalar_match_expect("native mixed unsigned",native_matchMixedU((double)UINT64_MAX,UINT64_MAX),1);
  scalar_match_expect("native mixed NaN",native_matchMixed(NAN,0),0);
  scalar_match_expect("native reverse NaN",native_matchReverse(0,NAN),0);
  scalar_match_expect("native false",native_matchBool(0),32);
  scalar_match_expect("native true",native_matchBool(1),31);
  scalar_match_expect("native scopes",native_matchChecks(),0);
#ifndef SCALAR_MATCH_SINGLE
  scalar_match_expect("LLVM mixed unsigned",reference_matchMixedU((double)UINT64_MAX,UINT64_MAX),1);
  scalar_match_expect("LLVM mixed NaN",reference_matchMixed(NAN,0),0);
  scalar_match_expect("LLVM reverse NaN",reference_matchReverse(0,NAN),0);
  scalar_match_expect("LLVM false",reference_matchBool(0),32);
  scalar_match_expect("LLVM true",reference_matchBool(1),31);
  scalar_match_expect("LLVM scopes",reference_matchChecks(),0);
#endif
}

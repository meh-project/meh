#define FLOAT_GLOBAL_DECL(prefix,symbol) \
extern double prefix##Wide(void) __asm__(symbol "FloatGlobalGetWide"); \
extern double prefix##Single(void) __asm__(symbol "FloatGlobalGetSingle"); \
extern double prefix##NegativeZero(void) __asm__(symbol "FloatGlobalGetNegativeZero"); \
extern double prefix##Tiny(void) __asm__(symbol "FloatGlobalGetTiny"); \
extern double prefix##Integer(void) __asm__(symbol "FloatGlobalGetInteger"); \
extern void prefix##SetWide(double) __asm__(symbol "FloatGlobalSetWide"); \
extern void prefix##SetSingle(double) __asm__(symbol "FloatGlobalSetSingle"); \
extern void prefix##SetInteger(int64_t) __asm__(symbol "FloatGlobalSetInteger"); \
extern void prefix##SetUnsigned(uint64_t) __asm__(symbol "FloatGlobalSetUnsigned"); \
extern void prefix##Round(void) __asm__(symbol "FloatGlobalRound"); \
extern int64_t prefix##Checks(void) __asm__(symbol "FloatGlobalChecks")
FLOAT_GLOBAL_DECL(native_float_global,"formatprobe.");
FLOAT_GLOBAL_DECL(reference_float_global,"mehfn.");
static uint64_t float_global_bits(double value) { uint64_t bits; memcpy(&bits,&value,sizeof bits); return bits; }
static void float_global_controls(void) {
  const struct {
    double (*wide)(void),(*single)(void),(*negative_zero)(void),(*tiny)(void),(*integer)(void);
    void (*set_wide)(double),(*set_single)(double),(*set_integer)(int64_t),(*round)(void); void (*set_unsigned)(uint64_t);
    int64_t (*checks)(void);
  } apis[]={
#define FLOAT_GLOBAL_API(p) {p##Wide,p##Single,p##NegativeZero,p##Tiny,p##Integer,p##SetWide,p##SetSingle,p##SetInteger,p##Round,p##SetUnsigned,p##Checks}
    FLOAT_GLOBAL_API(native_float_global),FLOAT_GLOBAL_API(reference_float_global)
#undef FLOAT_GLOBAL_API
  };
  const uint64_t patterns[]={0,UINT64_C(0x8000000000000000),UINT64_C(0x3ff0000000000001),1,UINT64_C(0x7fefffffffffffff),UINT64_C(0x7ff0000000000000),UINT64_C(0xfff0000000000000),UINT64_C(0x7ff8000000000021)};
  for(unsigned i=0;i<sizeof apis/sizeof apis[0];++i) {
    if(float_global_bits(apis[i].wide())!=UINT64_C(0x3ff0000000000001) || apis[i].single()!=16777217.0 ||
       float_global_bits(apis[i].negative_zero())!=UINT64_C(0x8000000000000000) ||
       float_global_bits(apis[i].tiny())!=1 || apis[i].integer()!=16777217.0) { fprintf(stderr,"floating global initialisers %u failed\n",i); abort(); }
    int64_t result=apis[i].checks();
    if(result) { fprintf(stderr,"floating globals %u check %lld failed\n",i,(long long)result); abort(); }
    for(unsigned k=0;k<sizeof patterns/sizeof patterns[0];++k) {
      double value; memcpy(&value,&patterns[k],sizeof value);
      apis[i].set_wide(value); apis[i].set_single(value);
      if(float_global_bits(apis[i].wide())!=patterns[k] || float_global_bits(apis[i].single())!=patterns[k]) abort();
    }
    const uint64_t unsigned_values[]={0,1,UINT64_C(0x8000000000000000),UINT64_MAX};
    for(unsigned k=0;k<sizeof unsigned_values/sizeof unsigned_values[0];++k) {
      apis[i].set_unsigned(unsigned_values[k]);
      if(apis[i].wide()!=(double)unsigned_values[k] || apis[i].single()!=(double)unsigned_values[k]) abort();
    }
    const int64_t integers[]={INT64_MIN,-16777217,0,16777217,INT64_MAX};
    for(unsigned k=0;k<sizeof integers/sizeof integers[0];++k) {
      apis[i].set_integer(integers[k]);
      if(apis[i].wide()!=(double)integers[k] || apis[i].single()!=(double)integers[k]) abort();
      apis[i].round(); if(apis[i].single()!=(double)(float)integers[k]) abort();
    }
  }
}

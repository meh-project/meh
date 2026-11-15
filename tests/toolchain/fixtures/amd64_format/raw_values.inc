extern int64_t native_raw_owned(void) __asm__("formatprobe.RawOwnedControls");
extern int64_t reference_raw_owned(void) __asm__("mehfn.RawOwnedControls");
static void raw_owned_controls(void) {
 int64_t (*controls[])(void)={native_raw_owned,reference_raw_owned};
 for(unsigned i=0;i<2;++i) {
  unsigned before=any_value_deaths; int64_t sum=any_value_death_sum;
  int64_t result=controls[i]();
  if(result || any_value_deaths-before!=2 || any_value_death_sum-sum!=1403) {
   fprintf(stderr,"raw owned values %u: result=%lld deaths=%u sum=%lld\n",i,(long long)result,any_value_deaths-before,(long long)(any_value_death_sum-sum)); abort();
  }
 }
}

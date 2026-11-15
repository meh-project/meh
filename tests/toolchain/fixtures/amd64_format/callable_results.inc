struct callable_result_pair { int64_t integer; double real; };
extern struct callable_result_pair native_callable_pair(int64_t) __asm__("formatprobe.CallableResultPair");
extern struct callable_result_pair reference_callable_pair(int64_t) __asm__("mehfn.CallableResultPair");
extern int64_t native_callable_checks(void) __asm__("formatprobe.CallableResultChecks");
extern int64_t reference_callable_checks(void) __asm__("mehfn.CallableResultChecks");
static unsigned callable_result_deaths;
static int64_t callable_result_sum;
void CallableResultDied(int64_t value) { ++callable_result_deaths; callable_result_sum+=value; }
static void callable_result_controls(void) {
  const struct {
    int64_t (*checks)(void);
    struct callable_result_pair (*pair)(int64_t);
  } apis[]={{native_callable_checks,native_callable_pair},{reference_callable_checks,reference_callable_pair}};
  for(unsigned i=0;i<sizeof apis/sizeof apis[0];++i) {
    unsigned deaths=callable_result_deaths; int64_t sum=callable_result_sum;
    int64_t result=apis[i].checks();
    if(result || callable_result_deaths!=deaths+3 || callable_result_sum!=sum+201) {
      fprintf(stderr,"callable results %u failed: %lld deaths %u sum %lld\n",i,(long long)result,callable_result_deaths-deaths,(long long)(callable_result_sum-sum)); abort();
    }
    const int64_t values[]={-17,0,19,16777217};
    for(unsigned k=0;k<sizeof values/sizeof values[0];++k) {
      struct callable_result_pair pair=apis[i].pair(values[k]);
      if(pair.integer!=values[k]+1 || pair.real!=(double)values[k]+0.5) abort();
    }
  }
}

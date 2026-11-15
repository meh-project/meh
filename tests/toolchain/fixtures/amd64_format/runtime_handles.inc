void *ChannelForeignEcho(void *value) { return value; }
#define CHANNEL_VALUE_DECL(prefix,symbol) \
extern uintptr_t prefix##Wrap(uint64_t) __asm__(symbol "ChannelWrap"); \
extern uint64_t prefix##Word(uintptr_t) __asm__(symbol "ChannelWord"); \
extern uintptr_t prefix##Echo(uintptr_t) __asm__(symbol "ChannelEcho"); \
extern uintptr_t prefix##Stack(int64_t,int64_t,int64_t,int64_t,int64_t,int64_t,uintptr_t,int64_t) __asm__(symbol "ChannelStack"); \
extern _Bool prefix##Absent(uintptr_t) __asm__(symbol "ChannelAbsent"); \
extern _Bool prefix##Equal(uintptr_t,uintptr_t) __asm__(symbol "ChannelEqual"); \
extern uintptr_t prefix##Load(uintptr_t) __asm__(symbol "ChannelLoad"); \
extern void prefix##Store(uintptr_t,uintptr_t) __asm__(symbol "ChannelStore"); \
extern uintptr_t prefix##Foreign(uintptr_t) __asm__(symbol "ChannelForeign"); \
extern int64_t prefix##Storage(uintptr_t) __asm__(symbol "ChannelStorage")
CHANNEL_VALUE_DECL(native_channel,"formatprobe.");
CHANNEL_VALUE_DECL(reference_channel,"mehfn.");
struct channel_value_api {
 uintptr_t (*wrap)(uint64_t); uint64_t (*word)(uintptr_t); uintptr_t (*echo)(uintptr_t);
 uintptr_t (*stack)(int64_t,int64_t,int64_t,int64_t,int64_t,int64_t,uintptr_t,int64_t);
 _Bool (*absent)(uintptr_t); _Bool (*equal)(uintptr_t,uintptr_t);
 uintptr_t (*load)(uintptr_t); void (*store)(uintptr_t,uintptr_t);
 uintptr_t (*foreign)(uintptr_t); int64_t (*storage)(uintptr_t);
};
#define CHANNEL_VALUE_API(prefix) {prefix##Wrap,prefix##Word,prefix##Echo,prefix##Stack,prefix##Absent,prefix##Equal,prefix##Load,prefix##Store,prefix##Foreign,prefix##Storage}
extern uint64_t native_mutex_transport(uint64_t,uint64_t) __asm__("formatprobe.MutexTransport");
extern uint64_t reference_mutex_transport(uint64_t,uint64_t) __asm__("mehfn.MutexTransport");
extern uint64_t native_waitgroup_transport(uint64_t,uint64_t) __asm__("formatprobe.WaitgroupTransport");
extern uint64_t reference_waitgroup_transport(uint64_t,uint64_t) __asm__("mehfn.WaitgroupTransport");
static void runtime_handle_controls(void) {
 const struct channel_value_api apis[]={CHANNEL_VALUE_API(native_channel),CHANNEL_VALUE_API(reference_channel)};
 for(unsigned i=0;i<2;++i) {
  const struct channel_value_api *api=&apis[i];
  uint64_t guard=UINT64_C(0x123456789abcdef0); uintptr_t value=(uintptr_t)&guard,slot=0;
  if(api->wrap(value)!=value || api->word(value)!=value || api->echo(value)!=value || api->foreign(value)!=value) abort();
  if(api->stack(1,2,3,4,5,6,value,7)!=value || api->stack(1,2,3,4,5,6,value,8)!=0) abort();
  if(!api->absent(0) || api->absent(value) || !api->equal(value,value) || api->equal(value,0)) abort();
  api->store((uintptr_t)&slot,value);
  if(slot!=value || api->load((uintptr_t)&slot)!=value) abort();
  api->store((uintptr_t)&slot,0);
  if(slot || api->load((uintptr_t)&slot)) abort();
  int64_t result=api->storage(value);
  if(result || guard!=UINT64_C(0x123456789abcdef0)) {
   fprintf(stderr,"channel transport %u: result=%lld\n",i,(long long)result); abort();
  }
 }
 uint64_t (*syncs[])(uint64_t,uint64_t)={native_mutex_transport,reference_mutex_transport,native_waitgroup_transport,reference_waitgroup_transport};
 for(unsigned i=0;i<sizeof syncs/sizeof syncs[0];++i) {
  uint64_t guard=UINT64_C(0x123456789abcdef0),slot=0;
  if(syncs[i]((uintptr_t)&guard,(uintptr_t)&slot)!=(uintptr_t)&guard || slot || guard!=UINT64_C(0x123456789abcdef0)) abort();
 }
}

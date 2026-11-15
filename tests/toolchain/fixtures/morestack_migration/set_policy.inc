extern void run_set(uintptr_t);
void set_trap(uintptr_t value) __asm__("trapWrite");
void set_trap(uintptr_t value) { (void)value; fail("unexpected nil set"); }
void set_abort(void) __asm__("runtimeAbort");
void set_abort(void) { fail("unexpected set abort"); }
void unused_set_string(uintptr_t value) __asm__("mehfn.strRelease");
void unused_set_string(uintptr_t value) { (void)value; fail("unexpected string release"); }
static uint64_t key_hash(uint64_t key) {
 uint64_t hash=UINT64_C(1469598103934665603);
 for(unsigned i=0;i<8;++i) { hash^=((unsigned char *)&key)[i]; hash*=UINT64_C(1099511628211); }
 return hash+1;
}
int main(void) {
 uint64_t hashes[16]={0},keys[16]={0};
 for(uint64_t key=0;key<8;++key) {
  uint64_t h=key_hash(key); unsigned i=h&15;
  while(hashes[i]) i=(i+1)&15;
  hashes[i]=h; keys[i]=key;
 }
 uintptr_t set[]={1,8,0,8,16,(uintptr_t)hashes,(uintptr_t)keys,0};
 capacity=65536; active=malloc(capacity); if(!active) fail("stack allocation");
 moving_top=(uintptr_t)active+capacity; moving_bait=moving_top-128;
 limit=(uintptr_t)active; migrations=0;
 memset(coro,0,sizeof coro); memset(exec,0,sizeof exec);
 coro[0]=(uintptr_t)exec; current_coro=(uintptr_t)coro;
 run_set((uintptr_t)set);
 unsigned found=0;
 for(unsigned i=0;i<16;++i) if(hashes[i] && keys[i]==moving_bait && hashes[i]==key_hash(moving_bait)) ++found;
 if(migrations!=1 || set[3]!=9 || found!=1 || exec[ROOT_OFFSET/8]) {
  fprintf(stderr,"runtime set frames: key slot changed (moves=%u count=%llu found=%u roots=%llx)\n",migrations,(unsigned long long)set[3],found,(unsigned long long)exec[ROOT_OFFSET/8]); return 1;
 }
 free(active); puts("set growth preserves key slots across stack migration"); return 0;
}

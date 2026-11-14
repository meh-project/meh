extern uintptr_t descriptor_allocator_lock __asm__("var.allocLock");
extern void descriptor_sdk_lock(void) __asm__("mehfn.syscallDescriptorLock");
extern void descriptor_sdk_unlock(void) __asm__("mehfn.syscallDescriptorUnlock");
#define DESCRIPTOR_DECL(prefix,symbol) \
extern void prefix##Lock(void) __asm__(symbol "DescriptorLock"); \
extern void prefix##Unlock(void) __asm__(symbol "DescriptorUnlock")
DESCRIPTOR_DECL(native_descriptor,"formatprobe.");
DESCRIPTOR_DECL(reference_descriptor,"mehfn.");
static int32_t descriptor_state(void) {
  /* Observe the real SDK word reserved for publication/fork. This private
     global belongs to the LLVM control provider, never to native clients. */
  if (!descriptor_allocator_lock) abort();
  return *(const volatile int32_t *)(descriptor_allocator_lock+4);
}
static void descriptor_controls(void) {
  void (*locks[])(void)={native_descriptorLock,reference_descriptorLock};
  void (*unlocks[])(void)={native_descriptorUnlock,reference_descriptorUnlock};
  for (unsigned i=0;i<2;++i) {
    if (descriptor_allocator_lock && descriptor_state()) abort();
    descriptor_sdk_lock(); if (descriptor_state()!=1) abort();
    unlocks[i](); if (descriptor_state()) abort();
    locks[i](); if (descriptor_state()!=1) abort();
    descriptor_sdk_unlock(); if (descriptor_state()) abort();
  }
}

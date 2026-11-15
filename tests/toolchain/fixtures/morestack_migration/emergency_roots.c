#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static uint64_t coro[(CORO_SIZE+7)/8],exec[(EXEC_SIZE+7)/8];
static uint64_t *old_records,*new_records;
static uintptr_t limit;
extern void RootPush(uint64_t) __asm__("rootabi.RootPush");
extern void RootPop(void) __asm__("rootabi.RootPop");
extern void RootRelocate(uint64_t,uint64_t,int64_t) __asm__("rootabi.RootRelocate");
extern void Emergency(uintptr_t) __asm__("emergency.Emergency");
uintptr_t meh_tls_coro_get(void) { return (uintptr_t)coro; }
uintptr_t meh_stack_limit(void) { return limit; }
uintptr_t meh_relocate_address(uintptr_t value,int64_t delta) { return value+(uintptr_t)delta; }
void roots_push(uint64_t block) __asm__("mehfn.coroRootsPush");
void roots_push(uint64_t block) { RootPush(block); }
void roots_pop(void) __asm__("mehfn.coroRootsPop");
void roots_pop(void) { RootPop(); }

int64_t copyEmergencyRoots(void) {
  memcpy(new_records,old_records,64);
  int64_t delta=(intptr_t)new_records-(intptr_t)old_records;
  RootRelocate((uintptr_t)old_records,(uintptr_t)old_records+64,delta);
  /* The migration policy publishes the new limit before its frame returns. */
  limit=1024;
  return 42;
}

int main(void) {
  old_records=calloc(8,sizeof *old_records); new_records=calloc(8,sizeof *new_records);
  if(!old_records || !new_records) return 2;
  coro[0]=(uintptr_t)exec;
  old_records[1]=1; old_records[2]=32; old_records[3]=8;
  old_records[4]=(uintptr_t)(old_records+6);
  exec[ROOT_OFFSET/8]=(uintptr_t)old_records;
  uint64_t counter=0;
  Emergency((uintptr_t)&counter);
  int valid=counter==42 && exec[ROOT_OFFSET/8]==(uintptr_t)new_records &&
      new_records[4]==(uintptr_t)(new_records+6);
  if(!valid) fprintf(stderr,"emergency raw frame hid or unlinked the moving root chain\n");
  free(old_records); free(new_records);
  return valid ? 0 : 1;
}

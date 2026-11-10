#include <stdint.h>
extern int64_t Loop(uintptr_t,int64_t) __asm__("plain.Loop");
int main(void) { uint32_t value=0; return Loop((uintptr_t)&value,1000)!=1000 || value!=1000; }

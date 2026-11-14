#include <stdint.h>
#ifdef __APPLE__
extern int64_t Deferred(int64_t) __asm__("_leaf.Exported");
#else
extern int64_t Deferred(int64_t) __asm__("leaf.Exported");
#endif
int main(void) { return Deferred(0) != 7 || Deferred(41) != 42; }

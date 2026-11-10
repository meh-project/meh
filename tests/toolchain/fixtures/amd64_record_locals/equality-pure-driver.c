#include <stdint.h>
#include <stdio.h>
extern int64_t Count(int64_t) __asm__("mehfn.Count");
extern int64_t Scope(int64_t) __asm__("mehfn.Scope");
int main(void)
{
	for (int64_t count=0;count<=64;count++) if (Count(count)!=count*3) return 1;
	for (int64_t seed=-19;seed<=19;seed++) if (!Scope(seed)) return 2;
	puts("Record equality: pure loops, private inlining and binding shadowing pass");return 0;
}

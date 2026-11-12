#include <stdint.h>
#include <stdbool.h>
#include <stdio.h>
struct large { int64_t x,y,z; };
struct mixed { bool flag; double real; int64_t narrow; };
extern uint64_t Address(struct large *) __asm__("mehfn.Address");
extern uint64_t Mutate(struct large *) __asm__("mehfn.Mutate");
extern int64_t Rebind(struct large *) __asm__("mehfn.Rebind");
extern uint64_t MixedAddress(struct mixed *) __asm__("mehfn.MixedAddress");
extern int64_t KernelMain(void) __asm__("mehfn.KernelMain");
int main(void)
{
	struct large original={17,23,31},argument=original;
	if (Address(&argument)!=(uintptr_t)&argument || Mutate(&argument)!=(uintptr_t)&argument || argument.x!=20 || original.x!=17) return 11;
	argument=original;
	if (Rebind(&argument)!=0 || argument.x!=17 || argument.y!=23 || argument.z!=31) return 12;
	struct mixed p={true,1.0+0x1p-30,515};
	if (MixedAddress(&p)!=(uintptr_t)&p || p.narrow!=515) return 13;
	int64_t result=KernelMain();
	printf("Parameter record addresses: %lld\n",(long long)result);
	return result!=0;
}

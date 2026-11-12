#include <stdint.h>
#include <stdio.h>
#include <limits.h>
extern int64_t StorageS8(int64_t,int64_t) __asm__("mehfn.StorageS8");
extern int64_t StorageS16(int64_t,int64_t) __asm__("mehfn.StorageS16");
extern int64_t StorageS32(int64_t,int64_t) __asm__("mehfn.StorageS32");
extern uint64_t StorageU8(uint64_t,int64_t) __asm__("mehfn.StorageU8");
extern uint64_t StorageU16(uint64_t,int64_t) __asm__("mehfn.StorageU16");
extern uint64_t StorageU32(uint64_t,int64_t) __asm__("mehfn.StorageU32");
extern int64_t KernelMain(void) __asm__("mehfn.KernelMain");
struct signed_case { int width; int64_t (*call)(int64_t,int64_t); };
struct unsigned_case { int width; uint64_t (*call)(uint64_t,int64_t); };
static const struct signed_case signed_cases[]={{8,StorageS8},{16,StorageS16},{32,StorageS32}};
static const struct unsigned_case unsigned_cases[]={{8,StorageU8},{16,StorageU16},{32,StorageU32}};
static int64_t signed_narrow(int64_t seed,int width)
{
	if (width==8) return (int8_t)seed;
	if (width==16) return (int16_t)seed;
	return (int32_t)seed;
}
static uint64_t unsigned_narrow(uint64_t seed,int width)
{
	if (width==8) return (uint8_t)seed;
	if (width==16) return (uint16_t)seed;
	return (uint32_t)seed;
}
int main(void)
{
	static const int64_t signed_seeds[]={INT64_MIN,-4294967299LL,-65539,-515,515,65539,4294967299LL,INT64_MAX};
	static const uint64_t unsigned_seeds[]={0,515,65539,4294967299ULL,UINT64_C(0x8000000000000000),UINT64_MAX};
	for (unsigned c=0;c<sizeof signed_cases/sizeof *signed_cases;c++)
		for (unsigned s=0;s<sizeof signed_seeds/sizeof *signed_seeds;s++)
			for (int mode=0;mode<10;mode++) {
				int64_t seed=signed_seeds[s];
				int64_t expected=(mode==3 || mode==6 || mode==7 || mode==8)?signed_narrow(seed,signed_cases[c].width):seed;
				int64_t actual=signed_cases[c].call(seed,mode);
				if (actual!=expected) { fprintf(stderr,"signed width=%d mode=%d seed=%lld expected=%lld actual=%lld\n",signed_cases[c].width,mode,(long long)seed,(long long)expected,(long long)actual);return 1; }
			}
	for (unsigned c=0;c<sizeof unsigned_cases/sizeof *unsigned_cases;c++)
		for (unsigned s=0;s<sizeof unsigned_seeds/sizeof *unsigned_seeds;s++)
			for (int mode=0;mode<10;mode++) {
				uint64_t seed=unsigned_seeds[s];
				uint64_t expected=(mode==3 || mode==6 || mode==7 || mode==8)?unsigned_narrow(seed,unsigned_cases[c].width):seed;
				uint64_t actual=unsigned_cases[c].call(seed,mode);
				if (actual!=expected) { fprintf(stderr,"unsigned width=%d mode=%d seed=%llu expected=%llu actual=%llu\n",unsigned_cases[c].width,mode,(unsigned long long)seed,(unsigned long long)expected,(unsigned long long)actual);return 2; }
			}
	if (KernelMain()!=0) return 3;
	puts("Narrow record storage: 420 independent C controls pass");
	return 0;
}

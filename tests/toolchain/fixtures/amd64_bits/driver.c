#include <stdint.h>
#include <stdio.h>
#ifndef BITS_PREFIX
#define BITS_PREFIX "bits."
#endif
#define DECL(name) extern uint64_t name(uint64_t) __asm__(BITS_PREFIX #name)
DECL(Swap8);DECL(Swap16);DECL(Swap32);DECL(Swap64);
DECL(Leading8);DECL(Leading16);DECL(Leading32);DECL(Leading64);
DECL(Trailing8);DECL(Trailing16);DECL(Trailing32);
DECL(Population8);DECL(Population16);DECL(Population32);DECL(Population64);DECL(Ordered);DECL(Predicates);
extern double Mixed(uint64_t,int64_t,double) __asm__(BITS_PREFIX "Mixed");
extern int64_t Trailing64(uint64_t) __asm__(BITS_PREFIX "Trailing64");
extern int64_t SignedTrailing(int64_t) __asm__(BITS_PREFIX "SignedTrailing");
static uint64_t lane(uint64_t value,unsigned width) { return width==64 ? value : value&((UINT64_C(1)<<width)-1); }
static uint64_t leading(uint64_t value,unsigned width)
{
	uint64_t count=0;value=lane(value,width);
	for (unsigned i=width;i>0 && !(value&(UINT64_C(1)<<(i-1)));i--) count++;
	return count;
}
static uint64_t trailing(uint64_t value,unsigned width)
{
	uint64_t count=0;value=lane(value,width);
	while (count<width && !(value&1)) { count++;value>>=1; }
	return count;
}
static uint64_t population(uint64_t value,unsigned width)
{
	uint64_t count=0;value=lane(value,width);
	for (unsigned i=0;i<width;i++) { count+=value&1;value>>=1; }
	return count;
}
static uint64_t swap(uint64_t value,unsigned width)
{
	uint64_t result=0;
	for (unsigned i=0;i<width/8;i++) { result=(result<<8)|(value&255);value>>=8; }
	return result;
}
#define CHECK(expression) do { if (!(expression)) { fprintf(stderr,"bit control failed at line %d: width=%u value=%016llx\n",__LINE__,width,(unsigned long long)value);return 1; } } while (0)
static int check(uint64_t value)
{
	uint64_t (*swaps[])(uint64_t)={Swap8,Swap16,Swap32,Swap64};
	uint64_t (*leaders[])(uint64_t)={Leading8,Leading16,Leading32,Leading64};
	uint64_t (*trailers[])(uint64_t)={Trailing8,Trailing16,Trailing32};
	uint64_t (*populations[])(uint64_t)={Population8,Population16,Population32,Population64};
	unsigned widths[]={8,16,32,64};
	for (unsigned i=0;i<4;i++) {
		unsigned width=widths[i];
		CHECK(swaps[i](value)==swap(value,width));
		CHECK(leaders[i](value)==leading(value,width));
		CHECK((i==3 ? (uint64_t)Trailing64(value) : trailers[i](value))==trailing(value,width));
		CHECK(populations[i](value)==population(value,width));
	}
	unsigned width=64;
	CHECK(SignedTrailing((int64_t)value)==(int64_t)trailing(value,64));
	CHECK(Ordered(value)==(value&255)+leading(value,64)+trailing(value,64)+population(value,64));
	CHECK(Predicates(value)==(leading(value,8)==0 ? 1u : 0u)+(trailing(value,16)==16 ? 2u : 0u)+(population(value,32)==0 ? 4u : 0u)+(swap(value,64)==value ? 8u : 0u));
	CHECK(Mixed(value,-3,2.5)==2.5-3+(double)population(value,64)+(double)leading(value,64)-(double)trailing(value,64));
	return 0;
}
int main(void)
{
	if (check_crc_primitives()) return 1;
	if (check_binary_lanes()) return 1;
	if (check_checked_lanes()) return 1;
	uint64_t seed=UINT64_C(0x0123456789abcdef);
	if (check(0) || check(UINT64_MAX) || check(seed)) return 1;
	for (unsigned i=0;i<64;i++) if (check(UINT64_C(1)<<i) || check(~(UINT64_C(1)<<i))) return 1;
	for (unsigned i=0;i<1024;i++) { seed^=seed<<13;seed^=seed>>7;seed^=seed<<17;if(check(seed)) return 1; }
	puts("Raw unary bit lanes: C oracle, zeroes, truncation, signed CTZ and evaluation order pass");
	return 0;
}

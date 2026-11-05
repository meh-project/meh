#define _POSIX_C_SOURCE 200809L
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <errno.h>
#ifdef __APPLE__
#define ASM_PREFIX "_"
#else
#define ASM_PREFIX ""
#endif
void unexpected_division_trap(uint64_t file,int64_t line) __asm__(ASM_PREFIX "mehfn.divZero");
void unexpected_division_trap(uint64_t file,int64_t line) { (void)file; fprintf(stderr,"unexpected division trap at Meh line %lld\n",(long long)line); exit(1); }
typedef int64_t (*signed_fn)(int64_t);
typedef uint64_t (*unsigned_fn)(uint64_t);
typedef double (*double_fn)(double);
#ifdef AMD64_COMPARE_THREE_WAY
#define CANDIDATE_LABEL "candidate."
#define BASE(name) baseline_##name
#define BASE_SIGNED(name) extern int64_t BASE(name)(int64_t) __asm__(ASM_PREFIX "baseline." #name);
#define BASE_UNSIGNED(name) extern uint64_t BASE(name)(uint64_t) __asm__(ASM_PREFIX "baseline." #name);
#define BASE_DOUBLE(name) extern double BASE(name)(double) __asm__(ASM_PREFIX "baseline." #name);
#else
#define CANDIDATE_LABEL "leaf."
#define BASE(name) candidate_##name
#define BASE_SIGNED(name)
#define BASE_UNSIGNED(name)
#define BASE_DOUBLE(name)
#endif
#define SIGNED(name) BASE_SIGNED(name) \
extern int64_t candidate_##name(int64_t) __asm__(ASM_PREFIX CANDIDATE_LABEL #name); \
extern int64_t llvm_##name(int64_t) __asm__(ASM_PREFIX "mehfn.leaf." #name)
#define UNSIGNED(name) BASE_UNSIGNED(name) \
extern uint64_t candidate_##name(uint64_t) __asm__(ASM_PREFIX CANDIDATE_LABEL #name); \
extern uint64_t llvm_##name(uint64_t) __asm__(ASM_PREFIX "mehfn.leaf." #name)
#define DOUBLE(name) BASE_DOUBLE(name) \
extern double candidate_##name(double) __asm__(ASM_PREFIX CANDIDATE_LABEL #name); \
extern double llvm_##name(double) __asm__(ASM_PREFIX "mehfn.leaf." #name)
SIGNED(Locals); SIGNED(Sum); SIGNED(While); SIGNED(NoStep); SIGNED(LoopShadow); SIGNED(WrapSigned); SIGNED(NarrowI32);
UNSIGNED(CallEightOdd); UNSIGNED(NarrowU8); UNSIGNED(Scramble); UNSIGNED(Quotient); DOUBLE(FloatRecurrence);
#ifdef AMD64_COMPARE_THREE_WAY
UNSIGNED(CallGP); DOUBLE(CallFP);
#endif
struct workload { const char *name; signed_fn s[3]; unsigned_fn u[3]; double_fn d[3]; uint64_t mask; int wide; };
#define S(name,mask) {#name,{BASE(name),candidate_##name,llvm_##name},{0},{0},mask,0}
#define U(name,mask) {#name,{0},{BASE(name),candidate_##name,llvm_##name},{0},mask,0}
#define D(name,mask) {#name,{0},{0},{BASE(name),candidate_##name,llvm_##name},mask,0}
static const struct workload workloads[]={
	S(Locals,127),S(Sum,127),S(While,127),S(NoStep,127),S(LoopShadow,127),U(CallEightOdd,127),
	S(WrapSigned,127),S(NarrowI32,UINT64_C(0xffffffff)),U(NarrowU8,65535),U(Scramble,65535),D(FloatRecurrence,127),
	U(Quotient,65535),{"QuotientWide",{0},{BASE(Quotient),candidate_Quotient,llvm_Quotient},{0},UINT64_MAX,1},
#ifdef AMD64_COMPARE_THREE_WAY
	U(CallGP,65535),D(CallFP,127)
#endif
};
static uint64_t now(void) { struct timespec t; if (clock_gettime(CLOCK_MONOTONIC,&t)) { perror("clock_gettime"); exit(2); } return (uint64_t)t.tv_sec*UINT64_C(1000000000)+(uint64_t)t.tv_nsec; }
static uint64_t run(const struct workload *w,unsigned backend,uint64_t count)
{
	uint64_t total=0;
	if (w->s[backend]) { signed_fn function=w->s[backend]; for (uint64_t i=0;i<count;i++) total+=(uint64_t)function((int64_t)(i&w->mask)); }
	else if (w->u[backend]) { unsigned_fn function=w->u[backend]; for (uint64_t i=0;i<count;i++) total+=function(w->wide ? (i*UINT64_C(0x9e3779b97f4a7c15))^(UINT64_C(1)<<63) : i&w->mask); }
	else { double_fn function=w->d[backend]; for (uint64_t i=0;i<count;i++) { double value=function((double)(i&w->mask)); uint64_t bits; memcpy(&bits,&value,8); total+=bits; } }
	return total;
}
int main(int argc,char **argv)
{
	#ifdef AMD64_COMPARE_THREE_WAY
	const char *usage="usage: compare WORKLOAD baseline|candidate|llvm ITERATIONS\n";
	const char *names[]={"baseline","candidate","llvm"};
#else
	const char *usage="usage: compare WORKLOAD native|llvm ITERATIONS\n";
	const char *names[]={"native","native","llvm"};
#endif
	if (argc!=4) { fputs(usage,stderr); return 2; }
	const struct workload *w=0; for (unsigned i=0;i<sizeof workloads/sizeof *workloads;i++) if (!strcmp(argv[1],workloads[i].name)) w=&workloads[i];
	unsigned backend=3; for (unsigned i=0;i<3;i++) if (!strcmp(argv[2],names[i])) backend=i;
	if (!w || backend==3) return 2;
	char *end; errno=0; uint64_t count=strtoull(argv[3],&end,10); if (errno || end==argv[3] || argv[3][0]=='-' || *end || !count) return 2;
	uint64_t expected=run(w,2,4096); if (run(w,0,4096)!=expected || run(w,1,4096)!=expected) { fprintf(stderr,"checksum mismatch: %s\n",w->name); return 1; }
	uint64_t start=now(),result=run(w,backend,count),elapsed=now()-start;
	printf("%s\t%s\t%llu\t%llu\t%llu\n",w->name,names[backend],(unsigned long long)count,(unsigned long long)elapsed,(unsigned long long)result); return 0;
}

#define _POSIX_C_SOURCE 200809L
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <setjmp.h>
#include <signal.h>
#include <sys/wait.h>
#include <unistd.h>
#include "lines.h"
#ifndef CHECK_RETURNING_PROVIDER
#define CHECK_RETURNING_PROVIDER 1
#endif
#ifndef DIVISION_SOURCE_SUFFIX
#define DIVISION_SOURCE_SUFFIX "/project/main.meh"
#endif
#define SIGNED(name) extern int64_t name(int64_t,int64_t) __asm__("mehfn.division." #name)
#define UNSIGNED(name) extern uint64_t name(uint64_t,uint64_t) __asm__("mehfn.division." #name)
SIGNED(Quotient);SIGNED(Remainder);SIGNED(CompoundQuotient);SIGNED(CompoundRemainder);SIGNED(Ordered);SIGNED(Unchecked);
UNSIGNED(UnsignedQuotient);UNSIGNED(UnsignedRemainder);
/* Native object exports use C widths; LLVM's private Meh labels retain widened
 * lanes. Declare each real ABI directly, with no forwarding adapter. */
#ifdef MEH_PRIVATE_ABI
typedef int64_t signed_lane;
typedef uint64_t unsigned_lane;
#else
typedef int32_t signed_lane;
typedef uint16_t unsigned_lane;
#endif
extern signed_lane NarrowQuotient(signed_lane,signed_lane) __asm__("mehfn.division.NarrowQuotient");
extern unsigned_lane NarrowRemainder(unsigned_lane,unsigned_lane) __asm__("mehfn.division.NarrowRemainder");
extern int64_t Pending(int64_t,int64_t,int64_t) __asm__("mehfn.division.Pending");
extern double Mixed(int64_t,int64_t,double) __asm__("mehfn.division.Mixed");
extern int64_t LiteralZero(int64_t) __asm__("mehfn.division.LiteralZero");
extern int64_t LiteralRemainderZero(int64_t) __asm__("mehfn.division.LiteralRemainderZero");
extern int64_t ReadEvaluations(void) __asm__("mehfn.division.ReadEvaluations");
static sigjmp_buf checkpoint;
static int trapping;
static volatile int64_t trap_line;
void division_zero(uint64_t file,int64_t line) __asm__("mehfn.divZero");
void division_zero(uint64_t file,int64_t line)
{
	if (trapping<0) return;
	const char *path=(const char *)(uintptr_t)file;
	if (!trapping || !path || !strstr(path,DIVISION_SOURCE_SUFFIX) || ((uintptr_t)__builtin_frame_address(0)&15)) {
		fputs("division trap source/alignment mismatch\n",stderr);abort();
	}
	trap_line=line;
	siglongjmp(checkpoint,1);
}
#define CHECK(expression) do { if (!(expression)) { fprintf(stderr,"division control failed at C line %d\n",__LINE__);return 1; } } while (0)
static int normal(uint64_t a,uint64_t b)
{
	if (!b) b=1;
	CHECK(UnsignedQuotient(a,b)==a/b);
	CHECK(UnsignedRemainder(a,b)==a%b);
	int64_t x=(int64_t)a,y=(int64_t)b;
	/* Signed minimum / -1 is outside the defined C/LLVM reference domain. */
	if (x==INT64_MIN && y==-1) y=1;
	CHECK(Quotient(x,y)==x/y);CHECK(Remainder(x,y)==x%y);
	CHECK(CompoundQuotient(x,y)==x/y);CHECK(CompoundRemainder(x,y)==x%y);
#ifndef MEH_HOSTED
	CHECK(Unchecked(x,y)==x/y);
#endif
	CHECK(Ordered(x,y)==x/y);CHECK(ReadEvaluations()==12);
	/* Keep the addition defined, while retaining a pending integer/FP value. */
	int64_t pending=x/y>INT64_MAX-7 ? -7 : 7;
	CHECK(Pending(x,y,pending)==x/y+pending);CHECK(Mixed(x,y,2.5)==2.5+(double)(x/y));
	int32_t narrow_x=(int32_t)a,narrow_y=(int32_t)b;
	if (!narrow_y || (narrow_x==INT32_MIN && narrow_y==-1)) narrow_y=1;
	CHECK(NarrowQuotient(narrow_x,narrow_y)==narrow_x/narrow_y);
	uint16_t short_y=(uint16_t)b;if (!short_y) short_y=1;
	CHECK(NarrowRemainder((uint16_t)a,short_y)==(uint16_t)((uint16_t)a%short_y));
	return 0;
}
#define TRAP(expression,expected) do { trapping=1;trap_line=0; if (!sigsetjmp(checkpoint,1)) { (void)(expression); CHECK(0); } trapping=0; CHECK(trap_line==(expected)); } while (0)
int main(void)
{
	uint64_t values[]={0,1,2,3,UINT64_MAX,UINT64_MAX-1,UINT64_C(0x8000000000000000),UINT64_C(0x7fffffffffffffff),UINT64_C(0x80000001),UINT64_C(0xffff)};
	for (size_t i=0;i<sizeof values/sizeof values[0];i++)
		for (size_t j=0;j<sizeof values/sizeof values[0];j++) if(normal(values[i],values[j])) return 1;
	uint64_t seed=UINT64_C(0x123456789abcdef);
	for (unsigned i=0;i<1024;i++) { seed^=seed<<13;seed^=seed>>7;seed^=seed<<17;if(normal(seed,seed>>29)) return 1; }
	TRAP(Quotient(-19,0),LINE_Quotient);
	TRAP(Remainder(19,0),LINE_Remainder);
	TRAP(UnsignedQuotient(UINT64_MAX,0),LINE_UnsignedQuotient);
	TRAP(UnsignedRemainder(UINT64_MAX,0),LINE_UnsignedRemainder);
	TRAP(NarrowQuotient(-19,0),LINE_NarrowQuotient);
	TRAP(NarrowRemainder(19,0),LINE_NarrowRemainder);
	TRAP(CompoundQuotient(-19,0),LINE_CompoundQuotient);
	TRAP(CompoundRemainder(19,0),LINE_CompoundRemainder);
	TRAP(Pending(19,0,7),LINE_Pending);
	TRAP(Mixed(19,0,2.5),LINE_Mixed);
	TRAP(LiteralZero(19),LINE_LiteralZero);
	TRAP(LiteralRemainderZero(19),LINE_LiteralRemainderZero);
	TRAP(Ordered(19,0),LINE_Ordered);CHECK(ReadEvaluations()==12);
#if CHECK_RETURNING_PROVIDER
	pid_t child=fork();CHECK(child>=0);
	if (!child) { trapping=-1;(void)LiteralZero(19);_exit(1); }
	int status=0;CHECK(waitpid(child,&status,0)==child);CHECK(WIFSIGNALED(status) && WTERMSIG(status)==SIGILL);
#endif
	puts("Division/remainder C oracle, source diagnostics, operand order and live values pass");
	return 0;
}

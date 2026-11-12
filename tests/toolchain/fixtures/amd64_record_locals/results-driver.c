#include <stdint.h>
#include <stdio.h>
struct pair { int64_t x,y; };
struct outer { struct pair pair;int64_t tail; };
struct private_outer { struct pair *pair;int64_t tail; };
extern struct pair *Make(struct pair *,int64_t) __asm__("mehfn.Make");
extern struct pair *Forward(struct pair *,int64_t) __asm__("mehfn.Forward");
extern struct outer *Nested(struct outer *,int64_t) __asm__("mehfn.Nested");
extern struct outer *Empty(struct outer *) __asm__("mehfn.Empty");
extern struct outer *Copy(struct outer *,struct private_outer *) __asm__("mehfn.Copy");
extern struct pair *Reconstruct(struct pair *,int64_t) __asm__("mehfn.Reconstruct");
extern int64_t Projection(int64_t) __asm__("mehfn.Projection");
extern struct pair *Pack(struct pair *,int64_t,int64_t,int64_t,int64_t,int64_t,int64_t,int64_t,double) __asm__("mehfn.Pack");
extern _Bool Equal(int64_t,int64_t) __asm__("mehfn.Equal");
extern int64_t Apply(int64_t) __asm__("mehfn.Apply");
extern int64_t NestedProjection(int64_t) __asm__("mehfn.NestedProjection");
extern int64_t KernelMain(void) __asm__("mehfn.KernelMain");
__attribute__((noinline)) static void clobber(void)
{
	volatile unsigned char bytes[1024];
	for (unsigned i=0;i<sizeof bytes;i++) bytes[i]=0xa5;
}
int main(void)
{
	struct pair p={0},q={0};struct outer r={0},s={{1,1},1};
	if (Make(&p,17)!=&p || Forward(&q,19)!=&q || Nested(&r,29)!=&r || Empty(&s)!=&s) return 1;
	clobber();
	if (p.x!=17 || p.y!=23 || q.x!=19 || q.y!=23) return 2;
	if (r.pair.x!=29 || r.pair.y!=23 || r.tail!=31 || s.pair.x || s.pair.y || s.tail) return 3;
	struct private_outer input={&p,47};
	if (Copy(&s,&input)!=&s) return 4;
	p.x=99;input.tail=101;clobber();
	if (s.pair.x!=17 || s.pair.y!=23 || s.tail!=47) return 5;
	if (Reconstruct(&q,19)!=&q || q.x!=19 || q.y!=42 || Projection(29)!=29) return 6;
	if (Pack(&q,1,2,3,4,5,6,7,8.0)!=&q || q.x!=362 || q.y!=23) return 7;
	if (!Equal(17,17) || Equal(17,19) || Apply(37)!=68 || NestedProjection(41)!=54) return 8;
	struct private_outer zero={0,59};
	if (Copy(&s,&zero)!=&s || s.pair.x || s.pair.y || s.tail!=59) return 9;
	if (KernelMain()) return 10;
	puts("Owned native results: flat/nested lifetimes, copies, projections, arguments and SysV scalar transport pass");return 0;
}

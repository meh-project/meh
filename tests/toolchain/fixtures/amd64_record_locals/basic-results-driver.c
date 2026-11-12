#include <stdint.h>
#include <stdio.h>
#if defined(__APPLE__)
#define MEH_SYMBOL(name) __asm__("_mehfn." name)
#else
#define MEH_SYMBOL(name) __asm__("mehfn." name)
#endif
struct pair { int64_t x,y; };
struct outer { struct pair pair;int64_t tail; };
extern struct pair *Make(struct pair *,int64_t) MEH_SYMBOL("Make");
extern struct pair *Forward(struct pair *,int64_t) MEH_SYMBOL("Forward");
extern struct outer *Nested(struct outer *,int64_t) MEH_SYMBOL("Nested");
extern struct outer *Empty(struct outer *) MEH_SYMBOL("Empty");
extern struct pair *Deferred(struct pair *,int64_t) MEH_SYMBOL("Deferred");
struct private_outer { struct pair *pair;int64_t tail; };
extern struct outer *Copy(struct outer *,struct private_outer *) MEH_SYMBOL("Copy");
extern struct pair *FromC(struct pair *,int64_t) MEH_SYMBOL("FromC");
struct pair Foreign(int64_t value) { return (struct pair){value+7,53}; }
extern int64_t KernelMain(void) MEH_SYMBOL("KernelMain");
__attribute__((noinline)) static void clobber(void)
{
	volatile unsigned char bytes[1024];
	for (unsigned i=0;i<sizeof bytes;i++) bytes[i]=0xa5;
}
int main(void)
{
	struct pair p={0},q={0};struct outer r={0},s={{-1,-1},-1};
	if (Make(&p,17)!=&p || Forward(&q,19)!=&q || Nested(&r,29)!=&r || Empty(&s)!=&s) return 1;
	clobber();
	if (p.x!=17 || p.y!=23 || q.x!=19 || q.y!=23) return 2;
	if (r.pair.x!=29 || r.pair.y!=23 || r.tail!=31) return 3;
	if (s.pair.x || s.pair.y || s.tail || KernelMain()) return 4;
	if (Deferred(&p,37)!=&p || p.x!=37 || p.y!=23) return 5;
	struct private_outer input={&p,47};
	if (Copy(&s,&input)!=&s) return 6;
	p.x=101;input.tail=103;clobber();
	if (s.pair.x!=37 || s.pair.y!=23 || s.tail!=47) return 7;
	if (FromC(&p,59)!=&p || p.x!=66 || p.y!=53) return 8;
	puts("Basic owned results: caller storage survives stack clobber; flat, nested, default and forwarded tuple values pass");return 0;
}

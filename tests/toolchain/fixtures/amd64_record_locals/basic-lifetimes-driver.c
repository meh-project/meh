#include <stdint.h>
#include <stdio.h>
struct pair { int64_t x; };
struct outer { struct pair *pair; };
extern struct outer *View(struct outer *) __asm__("mehfn.View");
int main(void)
{
	struct pair child={17};struct outer value={&child};
	if (View(&value)!=&value) return 1;
	child.x=23;
	if (View(&value)->pair->x!=23) return 2;
	puts("Basic nested lifetimes: borrowed results preserve their parameter lifetime");return 0;
}

#define _GNU_SOURCE
#include <pthread.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>

_Alignas(16) unsigned char heap[1048576] __asm__("__meh_heap_start");
__asm__(".globl __meh_heap_end\n.set __meh_heap_end, __meh_heap_start + 1048576");
extern uintptr_t allocate(uint64_t) __asm__("mehfn.Allocate");
extern void release(uintptr_t) __asm__("mehfn.Free");
extern uintptr_t cursor(void) __asm__("mehfn.Cursor");
enum { Threads=4, Count=4096 };
struct allocation { uintptr_t address; size_t size; unsigned char fill; };
static struct allocation results[Threads][Count];
static pthread_barrier_t barrier;
#define CHECK(test) do { if (!(test)) { fprintf(stderr,"allocator check failed at line %d\n",__LINE__);exit(1); } } while (0)
static void *worker(void *argument)
{
	size_t id=(size_t)argument;
	int rc=pthread_barrier_wait(&barrier); CHECK(rc==0 || rc==PTHREAD_BARRIER_SERIAL_THREAD);
	for (size_t n=0;n<Count;n++) {
		size_t size=1+(n%31); uintptr_t address=allocate(size);
		CHECK(address%16==0 && address>=(uintptr_t)heap && address+size<=(uintptr_t)(heap+sizeof heap));
		unsigned char fill=(unsigned char)(id*Count+n); memset((void *)address,fill,size);
		results[id][n]=(struct allocation){address,size,fill}; release(address);
	}
	return NULL;
}
static int compare(const void *left,const void *right)
{
	uintptr_t a=((const struct allocation *)left)->address,b=((const struct allocation *)right)->address;
	return (a>b)-(a<b);
}
static void must_trap(uint64_t size,uint64_t damaged_cursor)
{
	pid_t child=fork(); CHECK(child>=0);
	if (child==0) { if (damaged_cursor) *(uint64_t *)cursor()=damaged_cursor; (void)allocate(size); _exit(99); }
	int result=0; CHECK(waitpid(child,&result,0)==child); CHECK(WIFSIGNALED(result) && WTERMSIG(result)==SIGILL);
}
int main(void)
{
	// Concurrent first use exercises the zero cursor's compare-exchange path.
	pthread_t threads[Threads]; CHECK(pthread_barrier_init(&barrier,NULL,Threads)==0);
	for (size_t id=0;id<Threads;id++) CHECK(pthread_create(&threads[id],NULL,worker,(void *)id)==0);
	for (size_t id=0;id<Threads;id++) CHECK(pthread_join(threads[id],NULL)==0);
	CHECK(pthread_barrier_destroy(&barrier)==0);
	struct allocation ordered[Threads*Count]; memcpy(ordered,results,sizeof ordered);
	qsort(ordered,Threads*Count,sizeof ordered[0],compare);
	CHECK(ordered[0].address==(uintptr_t)heap);
	for (size_t n=0;n<Threads*Count;n++) {
		struct allocation a=ordered[n];
		if (n) CHECK(a.address>=ordered[n-1].address+ordered[n-1].size);
		for (size_t i=0;i<a.size;i++) CHECK(((unsigned char *)a.address)[i]==a.fill);
	}
	must_trap(UINT64_MAX,0); must_trap(UINT64_MAX-14,0); must_trap(UINT64_MAX-15,0);
	must_trap(sizeof heap,0); must_trap(32,UINT64_MAX-15);
	uintptr_t next=allocate(0); CHECK(next<=(uintptr_t)(heap+sizeof heap));
	uint64_t remaining=(uintptr_t)(heap+sizeof heap)-next;
	CHECK(allocate(remaining)==next); CHECK(allocate(0)==(uintptr_t)(heap+sizeof heap));
	must_trap(1,0); release(0);
	puts("Minimal allocator: concurrent first use, disjoint storage, bounds, overflow and no-op free pass");
	return 0;
}

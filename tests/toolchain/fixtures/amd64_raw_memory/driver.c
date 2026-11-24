#define _GNU_SOURCE
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdatomic.h>
#include <pthread.h>
#include <sys/mman.h>
#include <unistd.h>
#ifndef RAW_PREFIX
#define RAW_PREFIX "rawmem."
#endif
#define DECL(result,name,args) extern result name args __asm__(RAW_PREFIX #name)
DECL(int64_t,Read8,(uintptr_t,int64_t)); DECL(int64_t,Read16,(uintptr_t,int64_t));
DECL(int64_t,Read32,(uintptr_t,int64_t)); DECL(int64_t,Read64,(uintptr_t,int64_t));
DECL(void,Write8,(uintptr_t,int64_t,int64_t)); DECL(void,Write16,(uintptr_t,int64_t,int64_t));
DECL(void,Write32,(uintptr_t,int64_t,int64_t)); DECL(void,Write64,(uintptr_t,int64_t,int64_t));
DECL(int64_t,Typed8,(uintptr_t)); DECL(int64_t,Typed16,(uintptr_t)); DECL(int64_t,Typed32,(uintptr_t));
DECL(int64_t,TypedBool,(uintptr_t)); DECL(void,WriteBool,(uintptr_t,bool));
DECL(double,Float32,(uintptr_t,double)); DECL(double,Float64,(uintptr_t,double));
DECL(int64_t,Add32,(uintptr_t,int64_t)); DECL(int64_t,Add64,(uintptr_t,int64_t));
DECL(int64_t,CAS32,(uintptr_t,int64_t,int64_t)); DECL(int64_t,Atomic32,(uintptr_t)); DECL(int64_t,Atomic64,(uintptr_t));
DECL(int64_t,Volatile,(uintptr_t,int64_t)); DECL(int64_t,Ordered,(uintptr_t));
DECL(int64_t,OrderedFixed,(uintptr_t));
DECL(int64_t,OrderedCAS,(uintptr_t)); DECL(int64_t,Alias,(uintptr_t));
DECL(void,StoreTyped8,(uintptr_t,int64_t));
DECL(int64_t,VRead8,(uintptr_t)); DECL(int64_t,VRead16,(uintptr_t)); DECL(int64_t,VRead32,(uintptr_t));
DECL(void,VWrite8,(uintptr_t,int64_t)); DECL(void,VWrite16,(uintptr_t,int64_t)); DECL(void,VWrite32,(uintptr_t,int64_t));
DECL(int64_t,CopyBool,(uintptr_t,uintptr_t));
static _Atomic int32_t counter32;
static _Atomic int64_t counter64;
static _Atomic int32_t counterCAS;
static void *worker(void *unused)
{
	(void)unused;
	for (int n=0;n<50000;n++) {
		Add32((uintptr_t)&counter32,1); Add64((uintptr_t)&counter64,1);
		for (;;) { int64_t expected=Atomic32((uintptr_t)&counterCAS); if (CAS32((uintptr_t)&counterCAS,expected,expected+1)==expected) break; }
	}
	return NULL;
}
#define CHECK(test) do { if (!(test)) { fprintf(stderr,"raw memory check failed at line %d\n",__LINE__);return 1; } } while (0)
int main(void)
{
	long page=sysconf(_SC_PAGESIZE); CHECK(page>0);
	unsigned char *mapping=mmap(NULL,(size_t)page*3,PROT_NONE,MAP_PRIVATE|MAP_ANONYMOUS,-1,0); CHECK(mapping!=MAP_FAILED);
	unsigned char *memory=mapping+page; CHECK(mprotect(memory,(size_t)page,PROT_READ|PROT_WRITE)==0);
	uintptr_t end=(uintptr_t)(memory+page); uint64_t value=0;
	Write8(end-1,0,-1); CHECK(Read8(end-1,0)==255);
	Write16(end-2,0,-1); CHECK(Read16(end-2,0)==65535);
	Write32(end-4,0,-1); CHECK(Read32(end-4,0)==UINT32_MAX);
	Write64(end-8,0,INT64_MIN); CHECK(Read64(end-8,0)==INT64_MIN);
	Write64((uintptr_t)memory,1,INT64_MAX); CHECK(Read64((uintptr_t)memory+2,-1)==INT64_MAX);
	Write8(end-1,0,254); CHECK(!TypedBool(end-1)); CHECK(CopyBool(end-1,(uintptr_t)memory)==0);
	Write8(end-1,0,255); CHECK(CopyBool(end-1,(uintptr_t)memory)==1);
	WriteBool(end-1,false); CHECK(!TypedBool(end-1)); WriteBool(end-1,true); CHECK(Read8(end-1,0)==1 && TypedBool(end-1)==1);
	Write64(end-8,0,-1); CHECK(Typed8(end-8)==-1 && Typed16(end-8)==-1 && Typed32(end-8)==-1);
	CHECK(Float32(end-8,1.5)==1.5); memcpy(&value,(void *)(end-8),8); CHECK(value==UINT64_C(0x3ff8000000000000));
	CHECK(Float64(end-8,-1.25)==-1.25);
	StoreTyped8(end-8,-2); CHECK(Read64(end-8,0)==-2);
	VWrite8(end-1,255); CHECK(VRead8(end-1)==255);
	VWrite16(end-2,65535); CHECK(VRead16(end-2)==65535);
	VWrite32(end-4,UINT32_MAX); CHECK(VRead32(end-4)==UINT32_MAX);
	uintptr_t address=(uintptr_t)(memory+16);
	Write64(address,0,0); CHECK(Add32(address,INT32_MAX)==INT32_MAX && Add32(address,1)==INT32_MIN);
	CHECK(Atomic32(address)==UINT64_C(2147483648)); CHECK(CAS32(address,INT32_MIN,-1)==INT32_MIN);
	CHECK(CAS32(address,0,19)==-1 && Atomic32(address)==UINT32_MAX);
	Write64(address,0,-1); CHECK(Add64(address,1)==0 && Atomic64(address)==0);
	CHECK(Volatile(address,37)==37 && Alias(address)==1);
	CHECK(Ordered(address)==123); memcpy(&value,(void *)address,8); CHECK(value==0x12345678);
	CHECK(OrderedFixed(end-136)==13); memcpy(&value,(void *)(end-8),8); CHECK(value==0x12345678);
	Write64(address,0,0); CHECK(OrderedCAS(address)==123); CHECK(Atomic32(address)==0x12345678);
	pthread_t threads[4];
	for (int n=0;n<4;n++) CHECK(pthread_create(&threads[n],NULL,worker,NULL)==0);
	for (int n=0;n<4;n++) CHECK(pthread_join(threads[n],NULL)==0);
	CHECK(atomic_load(&counter32)==200000 && atomic_load(&counter64)==200000 && atomic_load(&counterCAS)==200000);
	CHECK(munmap(mapping,(size_t)page*3)==0);
	puts("Raw memory guard pages, typed values, evaluation order and concurrent atomics pass");
	return 0;
}

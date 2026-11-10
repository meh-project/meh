#define _GNU_SOURCE
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>
#ifndef BYTE_PREFIX
#define BYTE_PREFIX "mehfn."
#endif
#define DECL(type,name,args) extern type name args __asm__(BYTE_PREFIX #name)
DECL(uintptr_t,Copy,(uintptr_t,uintptr_t,uint64_t));
DECL(uintptr_t,Move,(uintptr_t,uintptr_t,uint64_t));
DECL(uintptr_t,Fill,(uintptr_t,int32_t,uint64_t));
DECL(int64_t,Compare,(uintptr_t,uintptr_t,uint64_t));
DECL(int64_t,Ordered,(uintptr_t,uintptr_t,uint64_t));
DECL(int64_t,Observe,(uintptr_t));
/* The captured object also contains its independent kernel entry. */
_Alignas(16) unsigned char heap[32] __asm__("__meh_heap_start");
#define CHECK(test) do { if (!(test)) { fprintf(stderr,"byte routine check failed at line %d\n",__LINE__);return 1; } } while (0)
static int sign(int64_t value) { return (value>0)-(value<0); }
static void pattern(unsigned char *data,size_t count,unsigned seed)
{
	for (size_t n=0;n<count;n++) data[n]=(unsigned char)(n*73+seed);
}
int main(void)
{
	long page=sysconf(_SC_PAGESIZE); CHECK(page>=4096);
	unsigned char *maps[3],*source,*target,*expected;
	for (size_t n=0;n<3;n++) {
		maps[n]=mmap(NULL,(size_t)page*3,PROT_NONE,MAP_PRIVATE|MAP_ANONYMOUS,-1,0); CHECK(maps[n]!=MAP_FAILED);
		CHECK(mprotect(maps[n]+page,(size_t)page,PROT_READ|PROT_WRITE)==0);
	}
	source=maps[0]+page;target=maps[1]+page;expected=maps[2]+page;
	pattern(source,(size_t)page,191); CHECK(mprotect(source,(size_t)page,PROT_READ)==0);
	static const size_t lengths[]={0,1,2,3,7,8,15,16,17,31,32,63,64,65,127,128,255};
	static const int32_t values[]={-257,-256,-255,-129,-1,0,1,127,128,255,256,257,INT32_MIN,INT32_MAX};
	for (size_t n=0;n<sizeof lengths/sizeof lengths[0];n++) {
		size_t count=lengths[n];
		for (size_t offset=0;offset<32;offset++) {
			size_t start=(size_t)page-count-offset;
			pattern(target,(size_t)page,31);memcpy(expected,target,(size_t)page);
			CHECK(Copy((uintptr_t)(target+start),(uintptr_t)(source+page-count),count)==(uintptr_t)(target+start));
			memcpy(expected+start,source+page-count,count);CHECK(memcmp(target,expected,(size_t)page)==0);
			CHECK(sign(Compare((uintptr_t)(target+start),(uintptr_t)(source+page-count),count))==0);
			CHECK(Compare((uintptr_t)(source+page-count),(uintptr_t)(source+page-count),count)==0);
			if (count) {
				target[start+count-1]^=128;
				CHECK(sign(Compare((uintptr_t)(target+start),(uintptr_t)(source+page-count),count))==sign(memcmp(target+start,source+page-count,count)));
			}
			for (size_t v=0;v<sizeof values/sizeof values[0];v++) {
				CHECK(Fill((uintptr_t)(target+start),values[v],count)==(uintptr_t)(target+start));
				memset(expected+start,values[v],count);CHECK(memcmp(target,expected,(size_t)page)==0);
			}
			if (count) {
				CHECK(sign(Compare((uintptr_t)(target+start),(uintptr_t)(source+page-count),count))==sign(memcmp(target+start,source+page-count,count)));
				target[start]=0; CHECK(Compare((uintptr_t)(target+start),(uintptr_t)(source+page-count),1)<0 || source[page-count]==0);
			}
		}
		for (int offset=-32;offset<=32;offset++) {
			size_t start=256, destination=(size_t)((int)start+offset);
			pattern(target,(size_t)page,17);memcpy(expected,target,(size_t)page);
			CHECK(Move((uintptr_t)(target+destination),(uintptr_t)(target+start),count)==(uintptr_t)(target+destination));
			memmove(expected+destination,expected+start,count);CHECK(memcmp(target,expected,(size_t)page)==0);
		}
		pattern(target,(size_t)page,23);memcpy(expected,target,(size_t)page);
		CHECK(Move((uintptr_t)(target+page-count),(uintptr_t)(source+page-count),count)==(uintptr_t)(target+page-count));
		memmove(expected+page-count,source+page-count,count);CHECK(memcmp(target,expected,(size_t)page)==0);
	}
	CHECK(Copy(0,0,0)==0 && Move(UINTPTR_MAX,0,0)==UINTPTR_MAX && Fill(0,-1,0)==0 && Compare(0,UINTPTR_MAX,0)==0);
	CHECK(Ordered((uintptr_t)target,(uintptr_t)source,31)==123 && memcmp(target,source,31)==0);
	CHECK(Observe((uintptr_t)target)==129);
	unsigned char low=0,high=255;
	CHECK(Compare((uintptr_t)&low,(uintptr_t)&high,1)<0 && Compare((uintptr_t)&high,(uintptr_t)&low,1)>0);
	for (size_t n=0;n<3;n++) CHECK(munmap(maps[n],(size_t)page*3)==0);
	puts("Byte routines: libc comparisons, guard pages, overlap, unsigned comparisons, fill reduction, ordering and alias writes pass");
	return 0;
}

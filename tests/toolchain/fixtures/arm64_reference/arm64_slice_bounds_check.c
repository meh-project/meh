#include <stdint.h>
#include <stdio.h>

struct slice_bounds_pair { int64_t start,count; };
extern struct slice_bounds_pair slice_bounds(int64_t,int64_t,int64_t);
static int64_t clamp(int64_t value,int64_t length) { if(value<0)return 0;return value>length?length:value; }
int check_slice_bounds(void)
{
	const int64_t lengths[]={0,1,2,3,100,INT64_MAX-1,INT64_MAX};
	const int64_t bounds[]={INT64_MIN,-1,0,1,2,3,99,100,INT64_MAX-1,INT64_MAX};
	for(unsigned length=0;length<7;length++)for(unsigned start=0;start<10;start++)for(unsigned end=0;end<10;end++) {
		int64_t first=clamp(bounds[start],lengths[length]),last=clamp(bounds[end],lengths[length]);
		int64_t count=last>first?last-first:0;
		struct slice_bounds_pair result=slice_bounds(lengths[length],bounds[start],bounds[end]);
		if(result.start!=first||result.count!=count) { fprintf(stderr,"slice bounds length %u start %u end %u failed\n",length,start,end);return 1; }
	}
	return 0;
}

#include <stdint.h>
#include <stdio.h>
#include <string.h>
#define DECL(n,d,p) extern void record_field_##n##_##d##_##p(const void *,void *)
#define DEPTH(n,d) DECL(n,d,false); DECL(n,d,true)
#define CASE(n) DEPTH(n,0); DEPTH(n,1); DEPTH(n,2)
CASE(0);CASE(1);CASE(2);CASE(3);CASE(4);CASE(5);CASE(6);CASE(7);CASE(8);CASE(9);CASE(10);CASE(11);
#define DEPTH_ROW(n,d) {record_field_##n##_##d##_false,record_field_##n##_##d##_true}
#define ROW(n) {DEPTH_ROW(n,0),DEPTH_ROW(n,1),DEPTH_ROW(n,2)}
int check_record_fields(void)
{
	void (*probes[12][3][2])(const void *,void *)={ROW(0),ROW(1),ROW(2),ROW(3),ROW(4),ROW(5),ROW(6),ROW(7),ROW(8),ROW(9),ROW(10),ROW(11)};
	const uint64_t patterns[]={0,UINT64_MAX,UINT64_C(0x8000000080008080),UINT64_C(0x39e1ac84d7526bf0)};
	const uint64_t guard=UINT64_C(0xdead7241ac69beef);
	for(unsigned shape=0;shape<12;shape++)for(unsigned depth=0;depth<3;depth++)for(unsigned packing=0;packing<2;packing++)for(unsigned pattern=0;pattern<4;pattern++) {
		uint64_t root[8],middle[8],leaf[8],canonical[8],expected_leaf[8],expected_canonical[8];
		for(unsigned word=0;word<8;word++)root[word]=middle[word]=leaf[word]=canonical[word]=guard;
		uint64_t *private=depth?leaf:root;
		if(depth)root[0]=(uintptr_t)(depth==1?leaf:middle);
		if(depth==2)middle[1]=(uintptr_t)leaf;
		if(packing) { private[1]=patterns[pattern];private[2]=~patterns[pattern]; }
		else { canonical[2]=patterns[pattern];canonical[3]=~patterns[pattern]; }
		memcpy(expected_leaf,private,sizeof expected_leaf);memcpy(expected_canonical,canonical,sizeof canonical);
		unsigned width=8;
		if(shape<4)width=1u<<shape;else if(shape<8)width=1u<<(shape-4);else if(shape==8)width=1;
		if(packing) {
			uint64_t value=0;memcpy(&value,private+1,width);
			if(shape<3&&(value&(UINT64_C(1)<<(width*8-1))))value|=UINT64_MAX<<(width*8);
			memcpy(expected_canonical+2,&value,shape==8?1:8);
			if(shape==10)expected_canonical[3]=private[2];
		} else {
			memcpy(expected_leaf+1,canonical+2,width);
			if(shape==10)expected_leaf[2]=canonical[3];
		}
		probes[shape][depth][packing](packing?(const void *)root:(const void *)canonical,packing?(void *)canonical:(void *)root);
		if(memcmp(private,expected_leaf,sizeof expected_leaf)||memcmp(canonical,expected_canonical,sizeof canonical)) {
			fprintf(stderr,"record field shape %u depth %u packing %u pattern %u failed\n",shape,depth,packing,pattern);return 1;
		}
		if(packing&&depth) {
			if(depth==1)root[0]=0;else middle[1]=0;
			for(unsigned word=0;word<8;word++)canonical[word]=expected_canonical[word]=guard;
			probes[shape][depth][packing](root,canonical);
			if(memcmp(canonical,expected_canonical,sizeof canonical)) { fputs("record field missing nested pointer wrote output\n",stderr);return 1; }
		}
	}
	return 0;
}

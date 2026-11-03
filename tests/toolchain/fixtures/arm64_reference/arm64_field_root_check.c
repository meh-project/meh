#include <stdint.h>
#include <stdio.h>

uint64_t *field_root_global __asm__("_var.field_root");
#define DECL(o,b,d) extern uint64_t *field_root_##o##_##b##_##d(uint64_t *,uint64_t)
#define ROW(o,b) DECL(o,b,0);DECL(o,b,1);DECL(o,b,2)
ROW(0,false);ROW(0,true);ROW(1,false);ROW(1,true);
ROW(2,false);ROW(2,true);ROW(3,false);ROW(3,true);
#define DEPTHS(o,b) {field_root_##o##_##b##_0,field_root_##o##_##b##_1,field_root_##o##_##b##_2}
#define OWNER(o) {DEPTHS(o,false),DEPTHS(o,true)}
extern uint64_t *field_root_edge_false_0(uint64_t *);
extern uint64_t *field_root_edge_false_32760(uint64_t *);
extern uint64_t *field_root_edge_true_0(uint64_t *);
extern uint64_t *field_root_edge_true_32760(uint64_t *);

int check_field_roots(void)
{
	uint64_t *(*probes[4][2][3])(uint64_t *,uint64_t)={OWNER(0),OWNER(1),OWNER(2),OWNER(3)};
	for(unsigned owner=0;owner<4;owner++)for(unsigned enabled=0;enabled<2;enabled++)for(unsigned depth=0;depth<3;depth++) {
		uint64_t leaf[2]={0,0},middle[2]={0,(uintptr_t)leaf},parent[2]={0,(uintptr_t)middle};
		leaf[1]=(uintptr_t)parent;
		uint64_t items[3]={(uintptr_t)leaf,(uintptr_t)parent,(uintptr_t)middle};
		uint64_t moved_items[3]={0,(uintptr_t)middle,0};
		uint64_t descriptor[4]={0,3,3,(uintptr_t)items};
		for(unsigned changed=0;changed<2;changed++) {
			if(changed) { parent[1]=(uintptr_t)leaf;descriptor[3]=(uintptr_t)moved_items; }
			field_root_global=changed?middle:parent;
			uint64_t *current_items=(uint64_t *)(uintptr_t)descriptor[3];
			uint64_t *expected=owner>=2?field_root_global:owner==1?(uint64_t *)(uintptr_t)current_items[1]:parent;
			for(unsigned level=0;level<depth;level++)expected=(uint64_t *)(uintptr_t)expected[1];
			uint64_t *actual=probes[owner][enabled][depth](owner==1?descriptor:parent,1);
			if(actual!=expected) {
				fprintf(stderr,"field root owner %u sanitizer %u depth %u replacement %u failed\n",owner,enabled,depth,changed);
				return 1;
			}
		}
	}
	uint64_t edges[4096]={0};
	edges[0]=(uintptr_t)&edges[1];edges[4095]=(uintptr_t)&edges[2];
	uint64_t *(*limits[2][2])(uint64_t *)={{field_root_edge_false_0,field_root_edge_false_32760},{field_root_edge_true_0,field_root_edge_true_32760}};
	for(unsigned enabled=0;enabled<2;enabled++)for(unsigned last=0;last<2;last++) {
		if(limits[enabled][last](edges)!=&edges[1+last]) {
			fprintf(stderr,"field root sanitizer %u boundary %u failed\n",enabled,last);return 1;
		}
	}
	return 0;
}

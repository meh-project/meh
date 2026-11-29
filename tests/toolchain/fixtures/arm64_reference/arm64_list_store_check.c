#include <stdint.h>
#include <stdio.h>
#include <string.h>

static unsigned mode,policy,operation,event_count,events[6],bad;
static uint64_t *descriptor,arrays[3][3],rhs_value,expected,old_value;
static unsigned char byte_arrays[3][3];
static void event(unsigned kind) { if(event_count<6)events[event_count]=kind;else bad=1;event_count++; }
static unsigned own_kind(void) { return mode==11?1:mode==12?3:mode==13?2:mode==14?4:0; }
static unsigned drop_kind(void) { return mode>=15?5:own_kind(); }
static void replace_items(unsigned row)
{
	descriptor[3]=(uintptr_t)(mode==5?(void *)byte_arrays[row]:(void *)arrays[row]);
}
static uint64_t installed(void) { return mode==5?((unsigned char *)(uintptr_t)descriptor[3])[1]:((uint64_t *)(uintptr_t)descriptor[3])[1]; }
uint64_t store_index(uint64_t *owner,uint64_t index)
{
	event(1);if(owner!=descriptor || index!=1)bad=1;return UINT64_MAX;
}
uint64_t store_rhs(uint64_t value)
{
	event(2);if(value!=rhs_value)bad=1;replace_items(1);
	arrays[0][1]=UINT64_MAX;byte_arrays[0][1]=255;
	__asm__ volatile("mov x9, #-1\nmov x10, #-1\nmov x11, #-1" ::: "x9","x10","x11");
	return value;
}
static uint64_t own(unsigned kind,uint64_t value)
{
	event(10+kind);if(kind!=own_kind() || value!=(mode==14?expected-UINT64_C(256):expected))bad=1;
	replace_items(2);return kind==4?value+256:value;
}
#define OWN(n) uint64_t store_own##n(uint64_t value) { return own(n,value); }
OWN(1) OWN(2) OWN(3) OWN(4)
static uint64_t drop(unsigned kind,uint64_t value)
{
	event(20+kind);if(kind!=drop_kind() || value!=old_value || installed()!=expected)bad=1;return UINT64_MAX;
}
#define DROP(n) uint64_t store_drop##n(uint64_t value) { return drop(n,value); }
DROP(1) DROP(2) DROP(3) DROP(4) DROP(5)
uint64_t store_root(uint64_t *owner) { event(30);if(owner!=descriptor || installed()!=expected)bad=1;return UINT64_MAX; }
#define DECL(n,p,b,o) extern void store_##n##_##p##_##b##_##o(uint64_t *,uint64_t,uint64_t)
#define POLICY(n,p) DECL(n,p,false,0);DECL(n,p,true,0)
#define ROW(n) POLICY(n,0);POLICY(n,1);POLICY(n,2)
ROW(0);ROW(1);ROW(2);ROW(3);ROW(4);ROW(5);ROW(6);ROW(7);ROW(8);ROW(9);ROW(10);ROW(11);ROW(12);ROW(13);ROW(14);ROW(15);ROW(16);ROW(17);
#define COMPOUND(n,o) DECL(n,0,false,o);DECL(n,0,true,o)
COMPOUND(0,1);COMPOUND(2,1);COMPOUND(3,1);COMPOUND(4,1);COMPOUND(5,1);COMPOUND(6,1);COMPOUND(7,1);COMPOUND(8,1);COMPOUND(9,1);COMPOUND(10,1);
COMPOUND(9,2);COMPOUND(9,3);COMPOUND(9,4);COMPOUND(10,2);COMPOUND(10,3);COMPOUND(10,4);
static uint64_t bits(double value) { uint64_t result;memcpy(&result,&value,8);return result; }
static uint64_t normalise(unsigned index,uint64_t value)
{
	if(index==1)return value!=0;
	const unsigned widths[]={64,64,8,16,32,8,16,32,64};
	if(index>=9 || widths[index]==64)return value;
	unsigned width=widths[index];uint64_t mask=(UINT64_C(1)<<width)-1,result=value&mask;
	if(index>=2&&index<=4&&(result&(UINT64_C(1)<<(width-1))))result|=~mask;
	return result;
}
static int execute(void (*probe)(uint64_t *,uint64_t,uint64_t),unsigned input,unsigned enabled)
{
	const uint64_t values[]={0,1,UINT64_MAX,UINT64_C(0x8000000000000080)};
	uint64_t owner[4]={0,3,3,0};descriptor=owner;
	uint64_t initial=values[(input+1)%4],replacement=30;rhs_value=values[input];expected=normalise(mode,rhs_value);
	// The RHS changes the descriptor's items before compound assignment
	// reads the captured index. Keep the two slots distinct to verify that order.
	if(operation) {
		if(mode==9 || mode==10) {
			const double left[]={-3.5,2.25,16,-0.0},right[]={2.25,4,-0.5,8};double a=left[(input+2)%4],b=right[input],result=0;
			initial=bits(left[input]);replacement=bits(a);rhs_value=bits(b);
			if(operation==1)result=a+b;else if(operation==2)result=a-b;else if(operation==3)result=a*b;else result=a/b;
			expected=bits(result);
		} else {
			replacement=values[(input+2)%4];
			expected=normalise(mode,normalise(mode,replacement)+normalise(mode,rhs_value));
		}
	}
	for(unsigned row=0;row<3;row++) {
		uint64_t value=row==0?initial:row==1?replacement:31;
		arrays[row][0]=17;arrays[row][1]=value;arrays[row][2]=43;
		byte_arrays[row][0]=17;byte_arrays[row][1]=(unsigned char)value;byte_arrays[row][2]=43;
	}
	unsigned own=own_kind(),release=drop_kind();old_value=arrays[own?2:1][1];if(mode==14)expected+=256;
	replace_items(0);bad=event_count=0;probe(owner,1,rhs_value);
	unsigned wanted[6]={1,2},count=2;if(own)wanted[count++]=10+own;if(release&&(policy!=1||mode>=15))wanted[count++]=20+release;if(policy!=2)wanted[count++]=30;
	if(event_count!=count || memcmp(events,wanted,count*sizeof *wanted) || installed()!=expected)bad=1;
	for(unsigned row=0;row<3;row++)if(arrays[row][0]!=17 || arrays[row][2]!=43 || byte_arrays[row][0]!=17 || byte_arrays[row][2]!=43)bad=1;
	if(bad) { fprintf(stderr,"list store type %u policy %u operation %u sanitizer %u input %u failed\n",mode,policy,operation,enabled,input);return 1; }
	return 0;
}
static unsigned box_pair,box_events;
static uint64_t *box_address;
struct store_pair { uint64_t first,second; };
struct store_pair store_box_pair(uint64_t first,uint64_t second)
{
	if(!box_pair || first!=box_address[0] || second!=box_address[1] || box_events++)bad=1;
	return (struct store_pair){UINT64_MAX,UINT64_MAX};
}
uint64_t store_box_free(uint64_t *box)
{
	uintptr_t alignment;__asm__ volatile("mov %0, sp" : "=r"(alignment));
	if(box!=box_address || (alignment&15) || box_events!=box_pair)bad=1;box_events++;return UINT64_MAX;
}
void store_box_release(uint64_t *box)
{
	if (box_pair) store_box_pair(box[0], box[1]);
	store_box_free(box);
}
extern void store_box_false(uint64_t *),store_box_true(uint64_t *);
int check_list_stores(void)
{
#define FUNCTIONS(n,p) {store_##n##_##p##_false_0,store_##n##_##p##_true_0}
#define PROBES(n) {FUNCTIONS(n,0),FUNCTIONS(n,1),FUNCTIONS(n,2)}
	void (*assignments[18][3][2])(uint64_t *,uint64_t,uint64_t)={PROBES(0),PROBES(1),PROBES(2),PROBES(3),PROBES(4),PROBES(5),PROBES(6),PROBES(7),PROBES(8),PROBES(9),PROBES(10),PROBES(11),PROBES(12),PROBES(13),PROBES(14),PROBES(15),PROBES(16),PROBES(17)};
	operation=0;
	for(mode=0;mode<18;mode++)for(policy=0;policy<3;policy++)for(unsigned enabled=0;enabled<2;enabled++)for(unsigned input=0;input<4;input++)if(execute(assignments[mode][policy][enabled],input,enabled))return 1;
#define ADD(n,o) {n,o,{store_##n##_0_false_##o,store_##n##_0_true_##o}}
	const struct { unsigned type,op;void (*probe[2])(uint64_t *,uint64_t,uint64_t); } compounds[]={ADD(0,1),ADD(2,1),ADD(3,1),ADD(4,1),ADD(5,1),ADD(6,1),ADD(7,1),ADD(8,1),ADD(9,1),ADD(10,1),ADD(9,2),ADD(9,3),ADD(9,4),ADD(10,2),ADD(10,3),ADD(10,4)};
	policy=0;
	for(unsigned test=0;test<sizeof compounds/sizeof *compounds;test++) { mode=compounds[test].type;operation=compounds[test].op;for(unsigned enabled=0;enabled<2;enabled++)for(unsigned input=0;input<4;input++)if(execute(compounds[test].probe[enabled],input,enabled))return 1; }
	for(box_pair=0;box_pair<2;box_pair++) { uint64_t box[]={17,29,43};box_address=box;box_events=bad=0;if(box_pair)store_box_true(box);else store_box_false(box);if(bad || box_events!=box_pair+1) { fprintf(stderr,"list box destruction %u failed\n",box_pair);return 1; } }
	return 0;
}

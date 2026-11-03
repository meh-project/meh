#include <stdint.h>
#include <stdio.h>
#include <string.h>

extern const uint64_t *cleanup_current_home(void);
extern void lifetime_retain_watch(void (*)(uint64_t,uint64_t));
extern void ownership_copy_watch(void (*)(uint64_t,uint64_t,uint64_t));
#define CAPTURE(n) extern void closure_capture_##n(uint64_t,uint64_t,uint64_t,uint64_t,uint64_t,uint64_t,uint64_t,uint64_t *)
CAPTURE(0); CAPTURE(1); CAPTURE(2); CAPTURE(3); CAPTURE(4); CAPTURE(5); CAPTURE(6); CAPTURE(7); CAPTURE(8);
CAPTURE(9); CAPTURE(10); CAPTURE(11); CAPTURE(12); CAPTURE(13); CAPTURE(14); CAPTURE(15); CAPTURE(16); CAPTURE(17);
CAPTURE(18); CAPTURE(19); CAPTURE(20); CAPTURE(21); CAPTURE(22); CAPTURE(23); CAPTURE(24);
struct capture_event { uint64_t kind, value, homes[7], object[8]; };
static struct capture_event actual[2], expected[2];
static uint64_t *current_object;
static unsigned actual_count, expected_count;
static void observe(uint64_t kind,uint64_t value)
{
	if (actual_count < 2) {
		actual[actual_count].kind = kind; actual[actual_count].value = value;
		memcpy(actual[actual_count].homes, cleanup_current_home(), sizeof actual[actual_count].homes);
		memcpy(actual[actual_count].object, current_object, sizeof actual[actual_count].object);
	}
	actual_count++;
}
static void observe_copy(uint64_t kind,uint64_t value,uint64_t context) { (void)context; observe(kind,value); }
static void expect(uint64_t kind,uint64_t value,const uint64_t *homes,const uint64_t *object)
{
	expected[expected_count].kind = kind; expected[expected_count].value = value;
	memcpy(expected[expected_count].homes, homes, sizeof expected[expected_count].homes);
	memcpy(expected[expected_count].object, object, sizeof expected[expected_count].object);
	expected_count++;
}
static void store(void *object,unsigned offset,uint64_t value,unsigned width) { memcpy((unsigned char *)object + offset,&value,width); }
int check_closure_captures(void)
{
	typedef void (*probe)(uint64_t,uint64_t,uint64_t,uint64_t,uint64_t,uint64_t,uint64_t,uint64_t *);
	probe probes[] = { closure_capture_0,closure_capture_1,closure_capture_2,closure_capture_3,closure_capture_4,closure_capture_5,closure_capture_6,closure_capture_7,closure_capture_8,closure_capture_9,closure_capture_10,closure_capture_11,closure_capture_12,closure_capture_13,closure_capture_14,closure_capture_15,closure_capture_16,closure_capture_17,closure_capture_18,closure_capture_19,closure_capture_20,closure_capture_21,closure_capture_22,closure_capture_23,closure_capture_24 };
	uint64_t values[] = { 0,1,UINT64_MAX,UINT64_C(0x8000000000000000),128,32768,UINT64_C(0x80000000),UINT64_C(0x37a9bce1726458df) };
	static const unsigned widths[] = { 8,1,1,2,4,1,2,4,8 };
	const uint64_t copy_mask = UINT64_C(0xa51c87603de294bf);
	lifetime_retain_watch(observe); ownership_copy_watch(observe_copy);
	for (unsigned mode=0; mode<sizeof probes/sizeof probes[0]; mode++) for (unsigned a=0; a<8; a++) {
		uint64_t object[8], result[7], after[8];
		for (unsigned word=0; word<8; word++) object[word]=UINT64_C(0x96182a754b30dcfe) ^ (UINT64_C(0x0101010101010101)*word);
		memcpy(after,object,sizeof after);
		uint64_t homes[]={ (uintptr_t)object,values[a],values[(a+1)%8],values[(a+2)%8],values[(a+3)%8],values[(a+4)%8],values[(a+5)%8] }, source_after[7];
		memcpy(source_after,homes,sizeof source_after); source_after[6]=(uintptr_t)object;
		actual_count=expected_count=0; memset(actual,0,sizeof actual); memset(expected,0,sizeof expected); current_object=object;
		if (mode<11) { unsigned width=mode<9?widths[mode]:8; store(after,16,mode==1?(homes[1]!=0):homes[1],width); }
		else if (mode<18) {
			static const unsigned kinds[]={7,6,8,9,10,11,6}; expect(kinds[mode-11],homes[1],homes,after);
			after[2]=homes[1]; if(mode==16)after[2]^=copy_mask; if(mode==17)after[3]=homes[2];
		}
		else if (mode<20) {
			if(mode==19) { expect(7,homes[1],homes,after);expect(7,homes[2],homes,after); }
			after[2]=homes[1];after[3]=homes[2];
		}
		else if (mode==20) {
			expect(7,homes[2],homes,after);expect(11,homes[3],homes,after);
			after[2]=homes[1];after[3]=homes[2];after[4]=homes[3]^copy_mask;
		}
		else if (mode<24) {
			if(mode!=23) { expect(7,homes[2],homes,after);expect(6,homes[3],homes,after); }
			for(unsigned word=0;word<4;word++)after[2+word]=homes[1+word];
			if(mode==23)source_after[2]=source_after[3]=source_after[4]=0;
		}
		else {
			expect(7,homes[1],homes,after);after[1]=homes[1];
			expect(11,homes[2],homes,after);after[3]=homes[2]^copy_mask;store(after,35,homes[3],1);
		}
		probes[mode](homes[0],homes[1],homes[2],homes[3],homes[4],homes[5],homes[6],result);
		if(memcmp(object,after,sizeof after)||memcmp(result,source_after,sizeof source_after)||actual_count!=expected_count||memcmp(actual,expected,sizeof actual)) {
			fprintf(stderr,"closure capture %u input %u failed (events %u/%u)\n",mode,a,actual_count,expected_count);return 1;
		}
	}
	lifetime_retain_watch(0); ownership_copy_watch(0); return 0;
}

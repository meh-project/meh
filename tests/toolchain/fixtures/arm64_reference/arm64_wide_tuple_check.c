#include <stdint.h>
#include <stdio.h>
#include <string.h>

extern const uint64_t *cleanup_current_home(void);
extern void lifetime_retain_watch(void (*)(uint64_t, uint64_t));
extern void ownership_copy_watch(void (*)(uint64_t, uint64_t, uint64_t));
typedef void (*probe)(uint64_t, uint64_t, uint64_t, uint64_t, uint64_t, uint64_t, uint64_t, uint64_t *);
#define DECLARE(t,a,b,c) extern void wide_leaf_##t##_##a##_##b##_##c(uint64_t,uint64_t,uint64_t,uint64_t,uint64_t,uint64_t,uint64_t,uint64_t *)
#define CELL(t,a,b) DECLARE(t,a,b,0); DECLARE(t,a,b,1)
#define ROW(t,a) CELL(t,a,0); CELL(t,a,1); CELL(t,a,2); CELL(t,a,3); CELL(t,a,4); CELL(t,a,5); CELL(t,a,6)
#define MATRIX(t) ROW(t,0); ROW(t,1); ROW(t,2); ROW(t,3); ROW(t,4); ROW(t,5); ROW(t,6)
MATRIX(0); MATRIX(1);
#define FUNCTIONS(t,a,b) {wide_leaf_##t##_##a##_##b##_0,wide_leaf_##t##_##a##_##b##_1}
#define FUNCTION_ROW(t,a) {FUNCTIONS(t,a,0),FUNCTIONS(t,a,1),FUNCTIONS(t,a,2),FUNCTIONS(t,a,3),FUNCTIONS(t,a,4),FUNCTIONS(t,a,5),FUNCTIONS(t,a,6)}
#define SIMPLE(n) extern void n(uint64_t,uint64_t,uint64_t,uint64_t,uint64_t,uint64_t,uint64_t,uint64_t *)
SIMPLE(wide_store_0); SIMPLE(wide_store_3); SIMPLE(wide_store_7); SIMPLE(wide_overlap); SIMPLE(wide_mark_0); SIMPLE(wide_mark_1);
struct event { uint64_t kind, value, home[7]; };
static struct event actual[4], expected[4];
static unsigned actual_count, expected_count;
static int bad_context;
static void observe(uint64_t kind, uint64_t value)
{
	if (actual_count < 4) {
		struct event *event = &actual[actual_count]; event->kind = kind; event->value = value;
		memcpy(event->home, cleanup_current_home(), sizeof event->home);
	}
	actual_count++;
}
static void observe_copy(uint64_t kind, uint64_t value, uint64_t context) { if (kind == 12 && context) bad_context = 1; observe(kind, value); }
static void expect(uint64_t kind, uint64_t value, const uint64_t *home)
{
	struct event *event = &expected[expected_count++]; event->kind = kind; event->value = value; memcpy(event->home, home, sizeof event->home);
}
static void secure(uint64_t *home, unsigned at, unsigned kind, unsigned tsan)
{
	static const uint64_t kinds[] = {0,7,6,8,9,10,11};
	if (!kind) return;
	expect(kinds[kind] + (kind == 6 && tsan), home[at], home);
	if (kind == 6) home[at] ^= UINT64_C(0xa51c87603de294bf);
}
int check_wide_tuples(void)
{
	probe functions[2][7][7][2] = {
		{FUNCTION_ROW(0,0),FUNCTION_ROW(0,1),FUNCTION_ROW(0,2),FUNCTION_ROW(0,3),FUNCTION_ROW(0,4),FUNCTION_ROW(0,5),FUNCTION_ROW(0,6)},
		{FUNCTION_ROW(1,0),FUNCTION_ROW(1,1),FUNCTION_ROW(1,2),FUNCTION_ROW(1,3),FUNCTION_ROW(1,4),FUNCTION_ROW(1,5),FUNCTION_ROW(1,6)}
	};
	uint64_t values[] = {0,1,UINT64_MAX,UINT64_C(0x8000000000000000)};
	lifetime_retain_watch(observe); ownership_copy_watch(observe_copy);
	for (unsigned tsan = 0; tsan < 2; tsan++) {
		for (unsigned first = 0; first < 7; first++) {
			for (unsigned second = 0; second < 7; second++) {
				for (unsigned clear = 0; clear < 2; clear++) {
					for (unsigned v = 0; v < 4; v++) {
						uint64_t input[] = {47,values[v],values[(v+1)%4],values[(v+2)%4],values[(v+3)%4],values[v],71}, after[7], output[7];
						memcpy(after,input,sizeof after); memset(actual,0,sizeof actual); memset(expected,0,sizeof expected); actual_count=0; expected_count=0; bad_context=0;
						if (clear) {
							if (first) after[1]=0;
							if (second) after[2]=0;
							after[3]=0; after[4]=0; after[5]=0;
						} else {
							secure(after,1,first,tsan); secure(after,2,second,tsan);
							expect(6,after[3],after); secure(after,5,6,tsan);
						}
						functions[tsan][first][second][clear](input[0],input[1],input[2],input[3],input[4],input[5],input[6],output);
						if (actual_count!=expected_count || memcmp(actual,expected,sizeof actual) || memcmp(output,after,sizeof after) || bad_context) {
							fprintf(stderr,"wide leaves %u/%u instrumented %u clear %u value %u failed (events %u/%u)\n",first,second,tsan,clear,v,actual_count,expected_count); return 1;
						}
					}
				}
			}
		}
	}
	lifetime_retain_watch(0); ownership_copy_watch(0);
	probe stores[] = {wide_store_0,wide_store_3,wide_store_7}; unsigned widths[] = {0,3,7};
	for (unsigned mode=0;mode<3;mode++) {
		for (unsigned v=0;v<4;v++) {
			uint64_t source[]={values[v],31,values[(v+1)%4],43,values[(v+2)%4],59,values[(v+3)%4]}, after[7]={0}, output[7];
			if (!widths[mode]) after[0]=(uint64_t)(uintptr_t)source; else memcpy(after,source,widths[mode]*sizeof *source);
			stores[mode]((uint64_t)(uintptr_t)source,0,0,0,0,0,0,output);
			if (memcmp(output,after,sizeof after)) { fprintf(stderr,"wide word copy mode %u value %u failed\n",mode,v); return 1; }
			wide_overlap(source[0],source[1],source[2],source[3],source[4],source[5],source[6],output);
			memcpy(after,source,sizeof after); after[1]=after[0]; after[2]=after[0]; after[3]=after[0];
			if (memcmp(output,after,sizeof after)) { fprintf(stderr,"wide forward overlap value %u failed\n",v); return 1; }
		}
	}
	for (unsigned v=0;v<4;v++) {
		uint64_t output[7], after[]={0,1,2,3,4,5,values[v]}; wide_mark_0(0,1,2,3,4,5,values[v],output);
		if (memcmp(output,after,sizeof after)) { fprintf(stderr,"unborrowed wide flag changed\n"); return 1; }
		after[6]=1; wide_mark_1(0,1,2,3,4,5,values[v],output);
		if (memcmp(output,after,sizeof after)) { fprintf(stderr,"wide flag ownership marker failed\n"); return 1; }
	}
	return 0;
}

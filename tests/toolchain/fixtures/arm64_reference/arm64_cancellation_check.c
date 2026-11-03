#include <stdint.h>
#include <stdio.h>

void meh_morestack(void) { __builtin_trap(); }
void embed_register(void) __asm__("_mehfn.embedRegister");
void embed_register(void) { __builtin_trap(); }
void cancel_slot_a(void) {}
void cancel_slot_b(void) {}
void cancel_slot_c(void) {}
void cancel_frame_release(void) __asm__("_mehfn.coroFrameRelease");
void cancel_frame_release(void) {}
struct table_expectation { uint64_t count;int64_t registration;int64_t offsets[3],flags[3]; };
static const struct table_expectation expectations[]={
	{0,-16,{0},{0}},
	{1,-48,{32},{0}},
	{3,-176,{-48,96,168},{0,160,-64}},
	{3,-176,{-48,96,168},{0,0,0}},
	{1,-32,{-32736},{-32728}},
	{0,-8,{0},{0}},
	{1,-40,{-8},{0}},
	{1,-48,{32},{0}},
};
static const struct table_expectation *expected;
static uint64_t *home;
static unsigned registrations,forgets,bad;
void cancel_table_home(uint64_t *table) { home=table; }
void cancel_frame_register(int64_t offset,void (*release)(void)) __asm__("_mehfn.coroFrameRegister");
void cancel_frame_register(int64_t offset,void (*release)(void))
{
	registrations++;
	if(!home||offset!=expected->registration||release!=cancel_frame_release) { bad=1;return; }
	if(home[0]!=expected->count) { bad=1;return; }
	void (*callbacks[3])(void)={cancel_slot_a,cancel_slot_b,cancel_slot_c};
	for(unsigned index=0;index<expected->count;index++) {
		if((int64_t)home[1+index*3]!=expected->offsets[index]||home[2+index*3]!=(uintptr_t)callbacks[index]||
			(int64_t)home[3+index*3]!=expected->flags[index])bad=1;
	}
}
void cancel_frame_forget(int64_t offset) __asm__("_mehfn.coroFrameForget");
void cancel_frame_forget(int64_t offset) { forgets++;if(offset!=expected->registration)bad=1; }
#define DECL(n) extern void cancel_table_case_##n(void)
DECL(0);DECL(1);DECL(2);DECL(3);DECL(4);DECL(5);DECL(6);DECL(7);
int check_cancellation_tables(void)
{
	void (*probes[])(void)={cancel_table_case_0,cancel_table_case_1,cancel_table_case_2,cancel_table_case_3,cancel_table_case_4,cancel_table_case_5,cancel_table_case_6,cancel_table_case_7};
	for(unsigned test=0;test<sizeof probes/sizeof probes[0];test++) {
		expected=&expectations[test];home=0;registrations=forgets=bad=0;
		probes[test]();
		if(bad||registrations!=1||forgets!=1) { fprintf(stderr,"cancellation table case %u failed\n",test);return 1; }
	}
	return 0;
}

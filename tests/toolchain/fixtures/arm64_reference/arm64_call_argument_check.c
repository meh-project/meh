#include <stdint.h>
#include <stdio.h>
#include <string.h>

extern const uint64_t *cleanup_current_home(void);
extern void lifetime_retain_watch(void (*)(uint64_t,uint64_t));
extern void ownership_copy_watch(void (*)(uint64_t,uint64_t,uint64_t));
struct pair { uint64_t first, second; };
#define NORMALISE(a,b) extern struct pair call_pair_norm_##a##_##b(uint64_t,uint64_t)
#define ROW(a) NORMALISE(a,0);NORMALISE(a,1);NORMALISE(a,2);NORMALISE(a,3);NORMALISE(a,4);NORMALISE(a,5);NORMALISE(a,6);NORMALISE(a,7);NORMALISE(a,8)
ROW(0);ROW(1);ROW(2);ROW(3);ROW(4);ROW(5);ROW(6);ROW(7);ROW(8);
#define FUNCTIONS(a) {call_pair_norm_##a##_0,call_pair_norm_##a##_1,call_pair_norm_##a##_2,call_pair_norm_##a##_3,call_pair_norm_##a##_4,call_pair_norm_##a##_5,call_pair_norm_##a##_6,call_pair_norm_##a##_7,call_pair_norm_##a##_8}
#define SCALAR(n) extern uint64_t call_scalar_##n(uint64_t)
SCALAR(0);SCALAR(1);SCALAR(2);SCALAR(3);SCALAR(4);SCALAR(5);SCALAR(6);SCALAR(7);SCALAR(8);
extern struct pair call_pair_0(uint64_t,uint64_t),call_pair_1(uint64_t,uint64_t),call_pair_2(uint64_t,uint64_t),call_pair_3(uint64_t,uint64_t);
extern double call_float_0(double),call_float_1(int64_t);
#define OBSERVED(n) extern void n(uint64_t,uint64_t,uint64_t,uint64_t,uint64_t,uint64_t,uint64_t,uint64_t *)
OBSERVED(call_literal_0);OBSERVED(call_literal_1);OBSERVED(call_literal_2);OBSERVED(call_wide_literal);OBSERVED(call_destructure);
struct event { uint64_t kind, value, home[7]; };
static struct event actual[2],expected[2];
static unsigned actual_count,expected_count;
static int observing_homes;
static void observe(uint64_t kind,uint64_t value)
{
	if (actual_count<2) { actual[actual_count].kind=kind;actual[actual_count].value=value;if(observing_homes)memcpy(actual[actual_count].home,cleanup_current_home(),sizeof actual[actual_count].home); }
	actual_count++;
}
static void observe_copy(uint64_t kind,uint64_t value,uint64_t context) { (void)context;observe(kind,value); }
static void expect(uint64_t kind,uint64_t value,const uint64_t *home)
{
	expected[expected_count].kind=kind;expected[expected_count].value=value;if(home)memcpy(expected[expected_count].home,home,sizeof expected[expected_count].home);expected_count++;
}
static void reset(void) { actual_count=0;expected_count=0;memset(actual,0,sizeof actual);memset(expected,0,sizeof expected); }
static uint64_t normalise(unsigned type,uint64_t value)
{
	static const unsigned widths[]={64,1,8,16,32,8,16,32,64};unsigned width=widths[type];
	if(type==1)return value!=0;
	if(width==64)return value;
	uint64_t mask=UINT64_MAX>>(64-width),result=value&mask;
	if(type>=2&&type<=4&&(result&(UINT64_C(1)<<(width-1))))result|=~mask;
	return result;
}
int check_call_arguments(void)
{
	uint64_t values[]={0,1,UINT64_MAX,UINT64_C(0x8000000000000000),128,32768,UINT64_C(0x80000000),UINT64_C(0x91726acfde80345b)};
	struct pair (*normalisers[9][9])(uint64_t,uint64_t)={FUNCTIONS(0),FUNCTIONS(1),FUNCTIONS(2),FUNCTIONS(3),FUNCTIONS(4),FUNCTIONS(5),FUNCTIONS(6),FUNCTIONS(7),FUNCTIONS(8)};
	uint64_t (*scalars[])(uint64_t)={call_scalar_0,call_scalar_1,call_scalar_2,call_scalar_3,call_scalar_4,call_scalar_5,call_scalar_6,call_scalar_7,call_scalar_8};
	for(unsigned a=0;a<9;a++)for(unsigned i=0;i<8;i++) {
		if(scalars[a](values[i])!=normalise(a,values[i])) { fprintf(stderr,"scalar argument %u input %u failed\n",a,i);return 1; }
		for(unsigned b=0;b<9;b++)for(unsigned j=0;j<8;j++) {
			struct pair result=normalisers[a][b](values[i],values[j]);
			if(result.first!=normalise(a,values[i])||result.second!=normalise(b,values[j])) { fprintf(stderr,"pair normalisation %u/%u input %u/%u failed\n",a,b,i,j);return 1; }
		}
	}
	struct pair (*pairs[])(uint64_t,uint64_t)={call_pair_0,call_pair_1,call_pair_2,call_pair_3};
	lifetime_retain_watch(observe);ownership_copy_watch(observe_copy);observing_homes=0;
	for(unsigned mode=0;mode<4;mode++)for(unsigned i=0;i<8;i++)for(unsigned j=0;j<8;j++) {
		reset();if(mode==1){expect(7,values[i],0);expect(7,values[j],0);}if(mode==3)expect(6,values[i],0);
		struct pair result=pairs[mode](values[i],values[j]);
		if(result.first!=values[i]||result.second!=values[j]||actual_count!=expected_count||memcmp(actual,expected,sizeof actual)){fprintf(stderr,"pair/interface argument %u input %u/%u failed\n",mode,i,j);return 1;}
	}
	for(unsigned i=0;i<8;i++) {
		double input,result;memcpy(&input,&values[i],sizeof input);result=call_float_0(input);
		if(memcmp(&result,&input,sizeof input)){fprintf(stderr,"floating argument bits %u failed\n",i);return 1;}
		int64_t integer;memcpy(&integer,&values[i],sizeof integer);result=call_float_1(integer);if(result!=(double)integer){fprintf(stderr,"integer widening argument %u failed\n",i);return 1;}
	}
	typedef void(*probe)(uint64_t,uint64_t,uint64_t,uint64_t,uint64_t,uint64_t,uint64_t,uint64_t *);
	probe literals[]={call_literal_0,call_literal_1,call_literal_2,call_wide_literal,call_destructure};observing_homes=1;
	for(unsigned mode=0;mode<5;mode++)for(unsigned i=0;i<8;i++)for(unsigned j=0;j<8;j++) {
		uint64_t input[]={values[i],values[j],values[(i+j)%8],41,47,53,59},after[7],output[7];memcpy(after,input,sizeof after);reset();
		if(mode==1){expect(7,input[0],input);expect(11,input[1],input);after[1]^=UINT64_C(0xa51c87603de294bf);}
		if(mode==3){expect(7,input[1],input);expect(11,input[2],input);after[2]^=UINT64_C(0xa51c87603de294bf);}
		if(mode==4){after[0]=input[1];after[1]=normalise(2,input[0]);after[2]=normalise(7,input[2]);}
		literals[mode](input[0],input[1],input[2],input[3],input[4],input[5],input[6],output);
		if(memcmp(output,after,sizeof after)||actual_count!=expected_count||memcmp(actual,expected,sizeof actual)){fprintf(stderr,"literal/destructure %u input %u/%u failed (events %u/%u)\n",mode,i,j,actual_count,expected_count);return 1;}
	}
	lifetime_retain_watch(0);ownership_copy_watch(0);return 0;
}

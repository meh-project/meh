#include <stdint.h>
#include <stdio.h>
#include <string.h>

#define DECL(n,b,s) extern void result_register_##n##_##b##_##s(const uint64_t *,uint64_t *)
#define HOME(n,b) DECL(n,b,false);DECL(n,b,true)
#define CASE(n) HOME(n,128);HOME(n,32760);HOME(n,32768)
CASE(0);CASE(1);CASE(2);CASE(3);CASE(4);CASE(5);CASE(6);CASE(7);CASE(8);CASE(9);CASE(10);CASE(11);CASE(12);CASE(13);CASE(14);
int check_result_registers(void)
{
#define PAIR(n,b) {result_register_##n##_##b##_false,result_register_##n##_##b##_true}
#define ROW(n) {PAIR(n,128),PAIR(n,32760),PAIR(n,32768)}
	void (*probes[15][3][2])(const uint64_t *,uint64_t *)={ROW(0),ROW(1),ROW(2),ROW(3),ROW(4),ROW(5),ROW(6),ROW(7),ROW(8),ROW(9),ROW(10),ROW(11),ROW(12),ROW(13),ROW(14)};
	const char *shapes[]={"","W","F","P","T","Q","WFP","PFTW","PPPP","TTWW","QQ","WWWWWWWW","FFFFFFFF","FfFfFfFfWWWWWWWW","BPNfT"};
	const uint64_t values[]={0,1,UINT64_MAX,UINT64_C(0x8000000000000000)},sentinel=UINT64_C(0x6ab347e192f508cd);
	const unsigned bases[]={128,32760,32768};
	for(unsigned shape=0;shape<15;shape++)for(unsigned home=0;home<3;home++)for(unsigned storing=0;storing<2;storing++)for(unsigned value=0;value<4;value++) {
		uint64_t data[16],before[16],output[34],expected[34];
		for(unsigned word=0;word<16;word++)data[word]=values[value]^(UINT64_C(0x1237c5498be2ad6f)*(word+1));
		memcpy(before,data,sizeof data);memset(output,0xa5,sizeof output);for(unsigned word=0;word<34;word++)expected[word]=sentinel;
		unsigned integer=0,floating=0,serial=0;
		for(const char *type=shapes[shape];*type;type++) {
			unsigned width=*type=='P'?2:*type=='T'?3:*type=='Q'?4:1;
			for(unsigned word=0;word<width;word++,serial++) {
				if(*type=='F'||*type=='f')expected[8+floating++]=data[serial];else expected[integer++]=data[serial];
				expected[17+serial]=data[serial];
			}
		}
		probes[shape][home][storing](data,output);
		if(memcmp(data,before,sizeof data)||memcmp(output,expected,sizeof output)) {
			fprintf(stderr,"result-register shape %u base %u storing %u value %u failed\n",shape,bases[home],storing,value);
			for(unsigned word=0;word<34;word++)if(output[word]!=expected[word])fprintf(stderr,"  word %u: got %016llx expected %016llx\n",word,(unsigned long long)output[word],(unsigned long long)expected[word]);
			return 1;
		}
	}
	return 0;
}

#include <stdint.h>
#include <stdio.h>
#include <string.h>

#define DECL(n,r,s) extern void call_load_##n##_##r##_##s(const uint64_t *,uint64_t *)
#define BANK(n,r) DECL(n,r,false);DECL(n,r,true)
#define CASE(n) BANK(n,0);BANK(n,1);BANK(n,7);BANK(n,8)
CASE(0);CASE(1);CASE(2);CASE(3);CASE(4);CASE(5);CASE(6);CASE(7);CASE(8);CASE(9);CASE(10);CASE(11);CASE(12);CASE(13);CASE(14);CASE(15);CASE(16);CASE(17);CASE(18);CASE(19);
int check_call_loads(void)
{
#define PAIR(n,r) {call_load_##n##_##r##_false,call_load_##n##_##r##_true}
#define ROW(n) {PAIR(n,0),PAIR(n,1),PAIR(n,7),PAIR(n,8)}
	void (*probes[20][4][2])(const uint64_t *,uint64_t *)={ROW(0),ROW(1),ROW(2),ROW(3),ROW(4),ROW(5),ROW(6),ROW(7),ROW(8),ROW(9),ROW(10),ROW(11),ROW(12),ROW(13),ROW(14),ROW(15),ROW(16),ROW(17),ROW(18),ROW(19)};
	const char *shapes[]={"","W","F","P","T","Q","WWWWWWWW","FFFFFFFF","WWWWWWWWW","FFFFFFFFF","WWWWWWWPW","WWWWWWTWW","WWWWWTTW","FWFPfWTFfPWWFFWfWf","PPPPPW","TTTF","QQQW","FfFfFfFfFfWWWWWWWWW","BNWfPF","TQPFWN"};
	const unsigned firsts[]={0,1,7,8};const uint64_t values[]={0,1,UINT64_MAX,UINT64_C(0x8000000000000000)},sentinel=UINT64_C(0x6ab347e192f508cd);
	for(unsigned shape=0;shape<20;shape++)for(unsigned bank=0;bank<4;bank++)for(unsigned stack=0;stack<2;stack++)for(unsigned value=0;value<4;value++) {
		uint64_t data[34],before[34],output[32],expected[32];
		for(unsigned word=0;word<34;word++)data[word]=values[value]^(UINT64_C(0x1237c5498be2ad6f)*(word+1));
		memcpy(before,data,sizeof data);memset(output,0xa5,sizeof output);for(unsigned word=0;word<32;word++)expected[word]=sentinel;
		unsigned integer=firsts[bank],floating=0,spilled=0,input=2;
		for(const char *type=shapes[shape];*type;type++) {
			unsigned width=*type=='P'?2:*type=='T'?3:*type=='Q'?4:1;
			if(*type=='F'||*type=='f') {
				if(floating<8)expected[8+floating]=data[input];else { if(spilled>=16)return 1;expected[16+spilled++]=data[input]; }
				floating++;
			} else {
				if(integer<8&&width>8-integer)integer=8;
				for(unsigned word=0;word<width;word++,integer++) {
					if(integer<8)expected[integer]=data[input+word];else { if(spilled>=16)return 1;expected[16+spilled++]=data[input+word]; }
				}
			}
			input+=width;
		}
		probes[shape][bank][stack](data,output);
		if(memcmp(data,before,sizeof data)||memcmp(output,expected,sizeof output)) {
			fprintf(stderr,"call-load shape %u first %u source %u value %u failed\n",shape,firsts[bank],stack,value);
			for(unsigned word=0;word<32;word++)if(output[word]!=expected[word])fprintf(stderr,"  word %u: got %016llx expected %016llx\n",word,(unsigned long long)output[word],(unsigned long long)expected[word]);
			return 1;
		}
	}
	return 0;
}

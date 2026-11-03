#include <stdint.h>
#include <stdio.h>
#include <string.h>
#define DECL(n,d,s) extern void external_arg_##n##_##d##_##s(const uint64_t *,uint64_t *)
#define CASE(n) DECL(n,0,false);DECL(n,0,true);DECL(n,33024,false);DECL(n,33024,true)
CASE(0);CASE(1);CASE(2);CASE(3);CASE(4);
static const int locations[5][9]={{0},{0,64,-1,-2,-9},{56,120,-1,-9,-10,-17},{0,8,64,72,-1,-9,-17,-18,-25},{0,56,64,120,-1,-2,-9}};
static const unsigned lengths[]={0,5,6,9,7};
static int boolean(unsigned shape,unsigned index)
{
	return (shape==1&&(index==2||index==3))||(shape==2&&(index==3||index==4))||(shape==3&&(index==6||index==7))||(shape==4&&(index==0||index==1||index==4||index==5));
}
int check_external_arguments(void)
{
#define ROW(n) {{external_arg_##n##_0_false,external_arg_##n##_0_true},{external_arg_##n##_33024_false,external_arg_##n##_33024_true}}
	void (*probes[5][2][2])(const uint64_t *,uint64_t *)={ROW(0),ROW(1),ROW(2),ROW(3),ROW(4)};
	const uint64_t patterns[]={0,UINT64_MAX,UINT64_C(0x8000000000000000),UINT64_C(0x39e1ac84d7526bf0)};
	const uint64_t sentinel=UINT64_C(0x6ab347e192f508cd),guard=UINT64_C(0xdead7241ac69beef);
	for(unsigned shape=0;shape<5;shape++)for(unsigned delta=0;delta<2;delta++)for(unsigned store=0;store<2;store++)for(unsigned pattern=0;pattern<4;pattern++) {
		uint64_t input[40],output[66],expected[64];
		for(unsigned word=0;word<40;word++)input[word]=patterns[pattern]^(UINT64_C(0xa315d479eb6208cf)*word);
		for(unsigned word=0;word<66;word++)output[word]=guard;
		for(unsigned word=0;word<64;word++)expected[word]=guard;
		memcpy(expected,input+16,16*sizeof(uint64_t));
		for(unsigned word=0;word<16;word++)expected[16+word]=store?input[16+word]:sentinel;
		for(unsigned index=0;index<lengths[shape];index++) {
			int location=locations[shape][index];
			if(store) {
				uint64_t value=0;
				if(location>=0)value=input[16+location/8];
				else memcpy(&value,(const uint8_t *)(input+32)+(-location-1),boolean(shape,index)?1:8);
				if(boolean(shape,index))value&=255;
				expected[32+index]=value;
			} else if(location>=0)expected[location/8]=input[index];
			else if(boolean(shape,index))((uint8_t *)(expected+16))[-location-1]=(uint8_t)input[index];
			else memcpy((uint8_t *)(expected+16)+(-location-1),input+index,8);
		}
		probes[shape][delta][store](input,output+1);
		if(output[0]!=guard||output[65]!=guard) { fputs("external argument output guard failed\n",stderr);return 1; }
		for(unsigned word=0;word<64;word++)if(output[1+word]!=expected[word]) {
			fprintf(stderr,"external arguments shape %u large %u store %u pattern %u word %u: got %llx expected %llx\n",shape,delta,store,pattern,word,(unsigned long long)output[1+word],(unsigned long long)expected[word]);return 1;
		}
	}
	return 0;
}

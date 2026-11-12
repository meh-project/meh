#include <stdint.h>
#include <stdio.h>
#ifndef BITS_PREFIX
#define BITS_PREFIX "bits."
#endif
#define CRC_DECL(name) extern uint64_t name(uint64_t,uint64_t,uint64_t) __asm__(BITS_PREFIX #name)
CRC_DECL(CRCByte);CRC_DECL(CRCWord);CRC_DECL(CRCStored);CRC_DECL(CRCOrdered);
extern uint64_t CRCSigned(int64_t,int64_t,int64_t) __asm__(BITS_PREFIX "CRCSigned");
extern double CRCLive(uint64_t,uint64_t,uint64_t,uint64_t,uint64_t,uint64_t,double) __asm__(BITS_PREFIX "CRCLive");
/* Declare the native C width and LLVM's widened private return directly. */
#ifdef BITS_PRIVATE_ABI
typedef uint64_t crc_return32;
#else
typedef uint32_t crc_return32;
#endif
extern crc_return32 CRCNarrow(uint64_t,uint64_t,uint64_t) __asm__(BITS_PREFIX "CRCNarrow");
extern crc_return32 CRCKnown(uint64_t) __asm__(BITS_PREFIX "CRCKnown");
static uint64_t crc_reference(uint64_t crc,uint64_t value,uint64_t polynomial,unsigned bytes)
{
	for (unsigned i=0;i<bytes;i++) {
		crc^=(value>>(i*8))&255;
		for (unsigned j=0;j<8;j++) crc=(crc>>1)^((crc&1) ? polynomial : 0);
	}
	return crc;
}
static int check_crc(uint64_t crc,uint64_t value,uint64_t polynomial)
{
	uint64_t byte=crc_reference(crc,value,polynomial,1),word=crc_reference(crc,value,polynomial,8);
	double live=2.5+(double)UINT64_C(0x123456789abcdef)+11.0+13.0+(double)word;
	if (CRCByte(crc,value,polynomial)!=byte || CRCWord(crc,value,polynomial)!=word || CRCSigned((int64_t)crc,(int64_t)value,(int64_t)polynomial)!=word || CRCNarrow(crc,value,polynomial)!=(uint32_t)byte || CRCStored(crc,value,polynomial)!=(uint32_t)byte || CRCOrdered(crc,value,polynomial)!=word || CRCLive(crc,value,polynomial,UINT64_C(0x123456789abcdef),11,13,2.5)!=live) {
		fprintf(stderr,"CRC failure: crc=%016llx value=%016llx polynomial=%016llx\n",(unsigned long long)crc,(unsigned long long)value,(unsigned long long)polynomial);return 1;
	}
	return 0;
}
static int check_crc_primitives(void)
{
	if (CRCKnown(UINT64_C(0xedb88320))!=UINT32_C(0xcbf43926) || CRCKnown(UINT64_C(0x82f63b78))!=UINT32_C(0xe3069283)) { fputs("CRC known-vector failure\n",stderr);return 1; }
	uint64_t polynomials[]={0,1,UINT64_C(0xedb88320),UINT64_C(0x82f63b78),UINT64_C(0x12345678),UINT64_C(0x100000001),UINT64_C(0x8000000000000000),UINT64_MAX};
	uint64_t seeds[]={0,1,UINT64_C(0xffffffff),UINT64_C(0x100000000),UINT64_C(0x8000000000000000),UINT64_MAX};
	for (unsigned p=0;p<sizeof polynomials/sizeof polynomials[0];p++)
		for (unsigned c=0;c<sizeof seeds/sizeof seeds[0];c++)
			for (unsigned byte=0;byte<256;byte++) if(check_crc(seeds[c],UINT64_C(0x123456789abcde00)|byte,polynomials[p])) return 1;
	uint64_t state=UINT64_C(0x123456789abcdef);
	for (unsigned i=0;i<1024;i++) { state^=state<<13;state^=state>>7;state^=state<<17;if(check_crc(state,state>>19,state^UINT64_C(0xedb88320))) return 1; }
	puts("CRC byte/word: known vectors, wide intermediates, narrow boundaries, signed bits and evaluation order pass");
	return 0;
}

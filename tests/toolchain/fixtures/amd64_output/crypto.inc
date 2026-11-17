#include <cpuid.h>
extern struct output_bytes *CryptoBlock(int64_t,struct output_bytes *,struct output_bytes *) __asm__(OUTPUT_PREFIX "CryptoBlock");
extern struct output_bytes *CryptoSeal(int64_t,struct output_bytes *,struct output_bytes *,struct output_bytes *,struct output_bytes *) __asm__(OUTPUT_PREFIX "CryptoSeal");
struct output_crypto_result { uintptr_t data,problem; };
extern struct output_crypto_result CryptoOpen(int64_t,struct output_bytes *,struct output_bytes *,struct output_bytes *,struct output_bytes *) __asm__(OUTPUT_PREFIX "CryptoOpen");
extern int64_t meh_aes_x86_available(void),meh_aes_subbyte(int64_t);
extern void meh_aes_product(uint64_t,uint64_t,uint64_t);
extern void meh_aes_encrypt(uint64_t,int64_t,uint64_t,uint64_t);
static unsigned crypto_nibble(unsigned value) {
 if(value>='0' && value<='9') return value-'0';
 if(value>='a' && value<='f') return value-'a'+10;
 fail("invalid crypto vector");return 0;
}
static struct output_bytes *crypto_hex(const char *text) {
 size_t size=strlen(text);if(size%2) fail("odd crypto vector");
 struct output_bytes *value=bytes_new((int64_t)(size/2));
 for(size_t i=0;i<size;i+=2) value->items[i/2]=(unsigned char)((crypto_nibble(text[i])<<4)|crypto_nibble(text[i+1]));
 return value;
}
static void crypto_keep(struct output_bytes *value) { ++value->refs; }
static void crypto_owned(struct output_bytes *value) { if(value->refs!=1) fail("crypto input ownership"); }
#ifndef OUTPUT_AES_DISABLED
/* Independent GF(2^8) inverse and affine map for all S-box input bytes. */
static unsigned crypto_multiply(unsigned a,unsigned b) {
 unsigned result=0;
 for(unsigned i=0;i<8;++i) { if(b&1) result^=a;b>>=1;a=((a<<1)^((a&128) ? 0x11b : 0))&255; }
 return result;
}
static unsigned crypto_subbyte(unsigned value) {
 unsigned inverse=1,power=value;
 for(unsigned exponent=254;exponent;exponent>>=1) { if(exponent&1) inverse=crypto_multiply(inverse,power);power=crypto_multiply(power,power); }
 unsigned result=inverse^0x63;
 for(unsigned shift=1;shift<=4;++shift) result^=((inverse<<shift)|(inverse>>(8-shift)))&255;
 return result;
}
static void crypto_primitives(void) {
 for(int64_t value=-256;value<512;++value)
  if(meh_aes_subbyte(value)!=(int64_t)crypto_subbyte((unsigned)value&255)) fail("AES substitution signed word ABI");
 static const uint64_t operands[][2]={{0,0},{1,UINT64_C(0x8000000000000000)},{UINT64_MAX,UINT64_MAX},{UINT64_C(0xfedcba9876543210),UINT64_C(0x8123456789abcdef)}};
 for(unsigned i=0;i<sizeof operands/sizeof operands[0];++i) {
  uint64_t a=operands[i][0],b=operands[i][1],expected[2]={0,0};
  for(unsigned bit=0;bit<64;++bit) if((b>>bit)&1) { expected[0]^=a<<bit;if(bit) expected[1]^=a>>(64-bit); }
  unsigned char product[18];memset(product,0xa5,sizeof product);
  meh_aes_product(a,b,(uintptr_t)&product[1]);
  if(product[0]!=0xa5 || product[17]!=0xa5 || memcmp(product+1,expected,sizeof expected)) fail("AES polynomial unsigned word ABI or write range");
 }
}
#endif
static void crypto_block(void) {
 struct output_bytes *key=crypto_hex("000102030405060708090a0b0c0d0e0f");
 struct output_bytes *input=crypto_hex("00112233445566778899aabbccddeeff");
 struct output_bytes *expected=crypto_hex("69c4e0d86a7b0430d8cdb78070b4c55a");
 crypto_keep(key);crypto_keep(input);
 struct output_bytes *result=CryptoBlock(40,key,input);
#ifdef OUTPUT_AES_DISABLED
 bytes_expect(result,NULL,0);
#else
 bytes_expect(result,expected->items,16);
 /* Expand independently in C, then exercise the original assembly C entry. */
 unsigned char keys[176];memcpy(keys,key->items,16);unsigned rc=1;
 for(unsigned i=16;i<sizeof keys;i+=4) {
  unsigned char word[4];memcpy(word,keys+i-4,4);
  if(i%16==0) { unsigned first=word[0];for(unsigned j=0;j<3;++j) word[j]=(unsigned char)crypto_subbyte(word[j+1]);word[3]=(unsigned char)crypto_subbyte(first);word[0]^=(unsigned char)rc;rc=crypto_multiply(rc,2); }
  for(unsigned j=0;j<4;++j) keys[i+j]=keys[i+j-16]^word[j];
 }
 unsigned char direct[18];memset(direct,0xa5,sizeof direct);memcpy(direct+1,input->items,16);
 meh_aes_encrypt((uintptr_t)keys,10,(uintptr_t)(direct+1),(uintptr_t)(direct+1));
 if(direct[0]!=0xa5 || direct[17]!=0xa5 || memcmp(direct+1,expected->items,16)) fail("AES direct C encrypt or in-place range");
#endif
 crypto_owned(key);crypto_owned(input);bytes_release((uintptr_t)result);
 input->length=15;crypto_keep(key);crypto_keep(input);result=CryptoBlock(2,key,input);bytes_expect(result,NULL,0);bytes_release((uintptr_t)result);
 input->length=16;key->length=15;crypto_keep(key);crypto_keep(input);result=CryptoBlock(2,key,input);bytes_expect(result,NULL,0);bytes_release((uintptr_t)result);
 crypto_owned(key);crypto_owned(input);
 bytes_release((uintptr_t)key);bytes_release((uintptr_t)input);bytes_release((uintptr_t)expected);
}
void output_crypto(void) {
 void *volatile frame=__builtin_frame_address(0);(void)frame;
 unsigned a,b,c,d;bool available=__get_cpuid(1,&a,&b,&c,&d) && (c&0x02000002)==0x02000002;
#ifdef OUTPUT_AES_DISABLED
 if(available || meh_aes_x86_available()!=0) fail("AES-disabled CPU control has AES capabilities");
#else
 if(!available || meh_aes_x86_available()!=1) fail("AES execution control requires AES and PCLMUL CPU capabilities");
 crypto_primitives();
#endif
 crypto_block();
 /* Existing cryptopkg known-answer controls: NIST, FIPS and Wycheproof. */
 static const struct { const char *key,*nonce;int64_t length;const char *sealed; } cases[]={
  {"00000000000000000000000000000000","000000000000000000000000",16,"0388dace60b6a392f328c2b971b2fe78ab6e47d42cec13bdf53a67b21257bddf"},
  {"00000000000000000000000000000000","000000000000000000000000",0,"58e2fccefa7e3061367f1d57a4e7455a"},
  {"00000000000000000000000000000000","0000000000000000",0,"0712703b4d409545c62ad2b3d7a53873"},
  {"000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f","000000000000000000000000",16,"0ebcb5deb52c83bd08a8a935182c91993862642986c953e87b3ce99b0decdf34"},
  {"00112233445566778899aabbccddeeff1021324354657687","029e0e777db092b12535d043012f09ba",40,"f83cee467336e1a09b75f24e9b4385c99c13e6af722256a66129ece961fe803b167bad206f5017fb09338a42f0acc14f97c064f52f5f1688"}
 };
 for(unsigned i=0;i<sizeof cases/sizeof cases[0];++i) {
  struct output_bytes *key=crypto_hex(cases[i].key),*nonce=crypto_hex(cases[i].nonce),*plain=bytes_new(cases[i].length),*expected=crypto_hex(cases[i].sealed),*aad=bytes_new(0);
  crypto_keep(key);crypto_keep(nonce);crypto_keep(aad);crypto_keep(plain);
  struct output_bytes *sealed=CryptoSeal(40,key,nonce,aad,plain);
#ifdef OUTPUT_AES_DISABLED
  bytes_expect(sealed,NULL,0);
#else
  bytes_expect(sealed,expected->items,expected->length);
#endif
  crypto_keep(key);crypto_keep(nonce);crypto_keep(aad);crypto_keep(expected);
  struct output_crypto_result opened=CryptoOpen(40,key,nonce,aad,expected);
#ifdef OUTPUT_AES_DISABLED
  if(!opened.problem) fail("AES-disabled open succeeded");
  bytes_expect((void *)opened.data,NULL,0);
#else
  if(opened.problem) fail("AES open rejected a valid vector");
  bytes_expect((void *)opened.data,plain->items,plain->length);
#endif
  bytes_release(opened.data);string_release(opened.problem);
  expected->items[0]^=1;crypto_keep(key);crypto_keep(nonce);crypto_keep(aad);crypto_keep(expected);
  opened=CryptoOpen(2,key,nonce,aad,expected);
  if(!opened.problem) fail("AES accepted tampering");
  bytes_expect((void *)opened.data,NULL,0);bytes_release(opened.data);string_release(opened.problem);
  crypto_owned(key);crypto_owned(nonce);crypto_owned(aad);crypto_owned(plain);crypto_owned(expected);
  bytes_release((uintptr_t)key);bytes_release((uintptr_t)nonce);bytes_release((uintptr_t)aad);bytes_release((uintptr_t)plain);bytes_release((uintptr_t)expected);bytes_release((uintptr_t)sealed);
 }
}

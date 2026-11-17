#define CHANNEL_DECLARE(suffix,type) extern type Channel##suffix(int64_t,type,bool) __asm__(OUTPUT_PREFIX "Channel" #suffix)
CHANNEL_DECLARE(I8,int8_t); CHANNEL_DECLARE(I16,int16_t); CHANNEL_DECLARE(I32,int32_t); CHANNEL_DECLARE(I64,int64_t);
CHANNEL_DECLARE(U8,uint8_t); CHANNEL_DECLARE(U16,uint16_t); CHANNEL_DECLARE(U32,uint32_t); CHANNEL_DECLARE(U64,uint64_t);
CHANNEL_DECLARE(Bool,bool); CHANNEL_DECLARE(F32,float); CHANNEL_DECLARE(F64,double);
#undef CHANNEL_DECLARE
extern int64_t ChannelDefaults(int64_t) __asm__(OUTPUT_PREFIX "ChannelDefaults");
extern bool ChannelWidened(void) __asm__(OUTPUT_PREFIX "ChannelWidened");
void output_channels(void) {
 void *volatile frame=__builtin_frame_address(0);(void)frame;
 if(ChannelDefaults(40)) fail("closed channel zero, dropped send or nested transfer");
 if(!ChannelWidened()) fail("channel float32 widened storage or explicit conversion");
#define CHANNEL_CHECK(suffix,type,minimum,maximum) do { \
 const type values[]={minimum,maximum,0,1}; \
 for(unsigned i=0;i<sizeof values/sizeof values[0];++i) for(unsigned second=0;second<2;++second) \
  if(Channel##suffix(40,values[i],(bool)second)!=values[i]) fail("channel scalar " #suffix); \
} while(0)
 CHANNEL_CHECK(I8,int8_t,INT8_MIN,INT8_MAX); CHANNEL_CHECK(I16,int16_t,INT16_MIN,INT16_MAX);
 CHANNEL_CHECK(I32,int32_t,INT32_MIN,INT32_MAX); CHANNEL_CHECK(I64,int64_t,INT64_MIN,INT64_MAX);
 CHANNEL_CHECK(U8,uint8_t,0,UINT8_MAX); CHANNEL_CHECK(U16,uint16_t,0,UINT16_MAX);
 CHANNEL_CHECK(U32,uint32_t,0,UINT32_MAX); CHANNEL_CHECK(U64,uint64_t,0,UINT64_MAX);
 CHANNEL_CHECK(Bool,bool,false,true);
#undef CHANNEL_CHECK
 static const uint32_t single[]={0,UINT32_C(0x80000000),1,UINT32_C(0x007fffff),UINT32_C(0x00800000),UINT32_C(0x3dcccccd),UINT32_C(0x7f7fffff),UINT32_C(0x7f800000),UINT32_C(0xff800000),UINT32_C(0x7fc12345)};
 for(unsigned i=0;i<sizeof single/sizeof single[0];++i) for(unsigned second=0;second<2;++second) {
  float input;memcpy(&input,&single[i],sizeof input);float output=ChannelF32(40,input,(bool)second);
  uint32_t bits;memcpy(&bits,&output,sizeof bits);if(bits!=single[i]) fail("channel float32 bits or widened layout");
 }
 static const uint64_t wide[]={0,UINT64_C(0x8000000000000000),1,UINT64_C(0x000fffffffffffff),UINT64_C(0x0010000000000000),UINT64_C(0x3fb999999999999a),UINT64_C(0x7fefffffffffffff),UINT64_C(0x7ff0000000000000),UINT64_C(0xfff0000000000000),UINT64_C(0x7ff8123456789abc)};
 for(unsigned i=0;i<sizeof wide/sizeof wide[0];++i) for(unsigned second=0;second<2;++second) {
  double input;memcpy(&input,&wide[i],sizeof input);double output=ChannelF64(40,input,(bool)second);
  uint64_t bits;memcpy(&bits,&output,sizeof bits);if(bits!=wide[i]) fail("channel float64 bits");
 }
}

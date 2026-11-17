struct output_bytes { int32_t refs; int64_t length,capacity; unsigned char *items; uint64_t storage,view; };
extern struct output_bytes *source_bytes_slice(uint64_t,int64_t,int64_t) __asm__("mehfn.bytesSlice");
extern struct output_bytes *bytes_new(int64_t) __asm__("mehfn.bytesNew");
extern void bytes_release(uint64_t) __asm__("mehfn.bytesRelease");
extern struct output_bytes *ByteSlice(int64_t,struct output_bytes *,int64_t,int64_t) __asm__(OUTPUT_PREFIX "ByteSlice");
extern void ByteDrop(struct output_bytes *) __asm__(OUTPUT_PREFIX "ByteDrop");
static void bytes_expect(struct output_bytes *value,const unsigned char *data,int64_t length) {
 if(!value || value->refs!=1 || value->length!=length || value->capacity!=length || !value->storage || value->view)
  {
   if(value) fprintf(stderr,"bytes refs=%d length=%lld capacity=%lld expected=%lld\n",value->refs,(long long)value->length,(long long)value->capacity,(long long)length);
   fail("slice result layout or ownership");
  }
 if(length && memcmp(value->items,data,(size_t)length)) fail("slice result bytes");
}
static __attribute__((noinline)) void bytes_direct(unsigned mode) {
 void *volatile frame=__builtin_frame_address(0);(void)frame;
 volatile unsigned char data[]={0,1,127,128,255,2,3};
 volatile struct output_bytes header={19,7,9,(unsigned char *)data,UINT64_MAX,17};
 static const struct { int64_t start,count,length; } cases[]={
  {1,4,4},{0,INT64_MAX,7},{6,INT64_MAX,1},{-1,4,0},
  {7,1,0},{0,0,0},{0,INT64_MIN,0},{INT64_MAX,1,0}
 };
 unsigned before=migrations;
 if(limit) limit=(uintptr_t)__builtin_frame_address(0);
 struct output_bytes *result=source_bytes_slice(mode==8 ? 0 : (uintptr_t)&header,
  mode==8 ? 0 : cases[mode].start,mode==8 ? 7 : cases[mode].count);
 if(limit && migrations==before) fail("byte slice entry did not grow its stack");
 int64_t length=mode==8 ? 0 : cases[mode].length;
 static const unsigned char expected[]={0,1,127,128,255,2,3};
 bytes_expect(result,expected+(mode==0 ? 1 : (mode==2 ? 6 : 0)),length);
 if(header.refs!=19 || header.length!=7 || header.capacity!=9 || header.storage!=UINT64_MAX || header.view!=17 || data[4]!=255)
  fail("byte slice changed its borrowed header or data");
 if(length) result->items[0]^=255;
 if(data[0]!=0 || data[1]!=1 || data[6]!=3) fail("byte slice aliases borrowed data");
 bytes_release((uintptr_t)result);
}
void output_bytes(void) {
 for(unsigned mode=0;mode<9;++mode) bytes_direct(mode);
 static const unsigned char expected[]={1,127,128,255};
 struct output_bytes *original=bytes_new(6);
 memcpy(original->items,(const unsigned char[]){0,1,127,128,255,2},6);
 for(unsigned mode=0;mode<3;++mode) {
  /* The Meh parameter consumes its own reference; the C owner stays alive. */
  ++original->refs;
  struct output_bytes *result=ByteSlice(40,original,mode==2 ? 5 : (mode==1 ? -9 : 1),mode==2 ? 1 : (mode==1 ? INT64_MAX : 5));
  bytes_expect(result,mode==1 ? original->items : expected,mode==2 ? 0 : (mode==1 ? 6 : 4));
  if(result==original || result->items==original->items) fail("recursive byte slice aliases its input");
  ByteDrop(result);
  if(original->refs!=1) fail("recursive byte slice source ownership");
 }
 bytes_release((uintptr_t)original);
}

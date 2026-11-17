struct calendar_parts { int32_t refs; int64_t length,capacity,*items; };
extern struct calendar_parts *source_local(int64_t) __asm__("mehfn.osLocal");
extern struct calendar_parts *LocalTime(int64_t,int64_t) __asm__(OUTPUT_PREFIX "LocalTime");
extern void LocalTimeDrop(struct calendar_parts *) __asm__(OUTPUT_PREFIX "LocalTimeDrop");
extern int64_t LocalTimeField(int64_t,int64_t,int64_t) __asm__(OUTPUT_PREFIX "LocalTimeField");
extern int64_t calendar_year(int64_t) __asm__("mehfn.localYear");
extern int64_t calendar_month(int64_t) __asm__("mehfn.localMonth");
extern int64_t calendar_day(int64_t) __asm__("mehfn.localDay");
extern int64_t calendar_hour(int64_t) __asm__("mehfn.localHour");
extern int64_t calendar_minute(int64_t) __asm__("mehfn.localMinute");
extern int64_t calendar_second(int64_t) __asm__("mehfn.localSecond");
extern int64_t calendar_weekday(int64_t) __asm__("mehfn.localWeekday");
extern int64_t calendar_yearday(int64_t) __asm__("mehfn.localYearday");
extern void calendar_list_release(uint64_t,uint64_t) __asm__("mehfn.listRelease");
static unsigned calendar_opens,calendar_reads,calendar_closes;
static unsigned char calendar_zone[128];
static size_t calendar_zone_size;
static void calendar_be(unsigned char *target,uint64_t value,unsigned width) {
 for(unsigned i=0;i<width;++i) target[i]=(unsigned char)(value>>(8*(width-i-1)));
}
static void calendar_fixture(unsigned mode) {
 memset(calendar_zone,0,sizeof calendar_zone);
 memcpy(calendar_zone,"TZif",4);calendar_zone[39]=1;calendar_zone_size=50;
 if(mode==2 || mode==3) calendar_be(calendar_zone+44,(uint32_t)(mode==2 ? 19800 : -18000),4);
 if(mode==4) calendar_zone_size=43;
 if(mode==5) calendar_zone[0]='X';
 if(mode==6) {
  calendar_zone[35]=1;calendar_zone[39]=2;
  calendar_be(calendar_zone+44,UINT32_MAX,4);calendar_zone[48]=1;
  calendar_be(calendar_zone+49,3600,4);calendar_be(calendar_zone+55,7200,4);calendar_zone_size=61;
 }
 if(mode==7) {
  calendar_zone[4]='2';memcpy(calendar_zone+50,"TZif2",5);
  calendar_zone[85]=1;calendar_zone[89]=2;
  calendar_be(calendar_zone+94,UINT64_C(2208988800),8);calendar_zone[102]=1;
  calendar_be(calendar_zone+109,(uint32_t)-3600,4);calendar_zone_size=115;
 }
 calendar_mode=mode;
}
static int64_t output_calendar_syscall(uint64_t number,uint64_t a0,uint64_t a1,uint64_t a2,uint64_t a3,uint64_t a4,uint64_t a5) {
 if(number==OPEN_SYSCALL) {
  if(strcmp((void *)(uintptr_t)a0,"/etc/localtime")) fail("unexpected calendar file");
  ++calendar_opens;return calendar_mode==1 ? -2 : 77;
 }
 if(a0!=77) return output_kernel_syscall(number,a0,a1,a2,a3,a4,a5);
 if(number==CLOSE_SYSCALL) { ++calendar_closes;return 0; }
 ++calendar_reads;
 if(calendar_mode==8) return -5;
 if(a2<calendar_zone_size) fail("calendar read buffer");
 memcpy((void *)(uintptr_t)a1,calendar_zone,calendar_zone_size);
 return (int64_t)calendar_zone_size;
}
static void calendar_expect(struct calendar_parts *parts,int64_t epoch) {
 int64_t offset=calendar_mode==2 ? 19800 : (calendar_mode==3 ? -18000 :
  (calendar_mode==6 ? (epoch>=-1 ? 7200 : 3600) : (calendar_mode==7 && epoch>=INT64_C(2208988800) ? -3600 : 0)));
 time_t shifted=(time_t)(epoch+offset);struct tm value;
 if(!gmtime_r(&shifted,&value)) fail("C calendar query");
 int64_t expected[]={value.tm_year+1900,value.tm_mon+1,value.tm_mday,value.tm_hour,value.tm_min,value.tm_sec,value.tm_wday,value.tm_yday};
 if(!parts || parts->refs!=1 || parts->length!=8 || parts->capacity<8 || !parts->items) fail("calendar result layout or ownership");
 for(unsigned i=0;i<8;++i) if(parts->items[i]!=expected[i]) {
  fprintf(stderr,"calendar mode=%u epoch=%lld field=%u actual=%lld expected=%lld\n",calendar_mode,(long long)epoch,i,(long long)parts->items[i],(long long)expected[i]);
  fail("local components differ from C");
 }
}
static __attribute__((noinline)) void calendar_direct(int64_t epoch) {
 void *volatile frame=__builtin_frame_address(0);(void)frame;
 unsigned before=migrations;
 if(limit) limit=(uintptr_t)__builtin_frame_address(0);
 struct calendar_parts *parts=source_local(epoch);
 if(limit && migrations==before) fail("calendar entry did not grow its stack");
 calendar_expect(parts,epoch);calendar_list_release((uintptr_t)parts,0);
}
static __attribute__((noinline)) void calendar_field(int64_t epoch,unsigned index,int64_t expected) {
 void *volatile frame=__builtin_frame_address(0);(void)frame;
 static int64_t (*const fields[])(int64_t)={calendar_year,calendar_month,calendar_day,calendar_hour,calendar_minute,calendar_second,calendar_weekday,calendar_yearday};
 unsigned before=migrations;
 if(limit) limit=(uintptr_t)__builtin_frame_address(0);
 int64_t actual=fields[index](epoch);
 if(limit && migrations==before) fail("calendar field entry did not grow its stack");
 if(actual!=expected || LocalTimeField(20,epoch,index)!=expected) fail("local field differs from components");
}
void output_calendar(void) {
 void *volatile frame=__builtin_frame_address(0);(void)frame;
 static const int64_t epochs[]={INT64_C(-2208988800),-2,-1,0,INT64_C(951782400),INT64_C(2147483647),INT64_C(2147483648),INT64_C(2208988799),INT64_C(2208988800),INT64_C(32503680000)};
 for(unsigned mode=1;mode<=8;++mode) {
  calendar_fixture(mode);calendar_opens=calendar_reads=calendar_closes=0;
  for(unsigned i=0;i<sizeof epochs/sizeof epochs[0];++i) {
   /* Apply the policy's migration cap to each independent pressure case. */
   migrations=0;
   calendar_direct(epochs[i]);
   struct calendar_parts *parts=LocalTime(20,epochs[i]);
   calendar_expect(parts,epochs[i]);
   for(unsigned field=0;field<8;++field) calendar_field(epochs[i],field,parts->items[field]);
   LocalTimeDrop(parts);
  }
  unsigned calls=18*(unsigned)(sizeof epochs/sizeof epochs[0]);
  if(calendar_opens!=calls || calendar_reads!=(mode==1 ? 0 : calls) || calendar_closes!=(mode==1 ? 0 : calls)) fail("calendar descriptor lifetime");
 }
 calendar_mode=0;
}

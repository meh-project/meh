/* These controls verify the renderer ABI independently of its implementation.
   Static output is checked literally; dynamic rendering returns a known token. */
extern struct text *FormatTemplateLifetime(void) __asm__("strings.FormatTemplateLifetime");
extern struct text *FormatStringLifetime(void) __asm__("strings.FormatStringLifetime");
extern struct text *FormatListLifetime(void) __asm__("strings.FormatListLifetime");
extern struct text *FormatMapLifetime(void) __asm__("strings.FormatMapLifetime");
extern struct text *FormatIntegerExpressions(void) __asm__("strings.FormatIntegerExpressions");
extern int64_t FormatShadow(void) __asm__("strings.FormatShadow");
extern struct text *FormatStatic(void) __asm__("strings.FormatStatic");
#ifdef LLVM_PRIVATE_ABI
/* Private Meh integer lanes are widened words. The native public declaration
   below deliberately keeps narrow C arguments to test entry normalisation. */
extern struct text *FormatScalar(bool,int64_t,uint64_t,double,struct text *) __asm__("strings.FormatScalar");
#else
extern struct text *FormatScalar(bool,int8_t,uint16_t,double,struct text *) __asm__("strings.FormatScalar");
#endif
extern struct text *FormatCollections(void) __asm__("strings.FormatCollections");
extern void FormatDynamic(struct text *,int64_t) __asm__("strings.FormatDynamic");
extern void FormatIgnored(struct text *) __asm__("strings.FormatIgnored");
extern void FormatSingle(void) __asm__("strings.FormatSingle");
extern struct text *FormatNoValues(struct text *) __asm__("strings.FormatNoValues");
static bool format_flag;
static int64_t format_signed;
static uint64_t format_unsigned,format_float_bits;
static unsigned format_mode,format_calls,format_writes,format_ansi_queries;
static bool format_ansi;
static unsigned char format_out[2][256];
static size_t format_lengths[2];
void format_write(int64_t fd,uintptr_t data,int64_t length) __asm__("mehfn.runtimeWriteLiteral");
void format_write(int64_t fd,uintptr_t data,int64_t length) {
 if(fd<1 || fd>2 || length<0 || (uint64_t)length>256-format_lengths[fd-1]) fail("format writer ABI");
 memcpy(format_out[fd-1]+format_lengths[fd-1],(void *)data,(size_t)length);
 format_lengths[fd-1]+=(size_t)length; ++format_writes; CLOBBER();
}
bool format_destination(int64_t fd) __asm__("mehfn.fmtDestinationAnsi");
bool format_destination(int64_t fd) { if(fd!=1) fail("format destination ABI"); ++format_ansi_queries; CLOBBER(); return format_ansi; }
static void format_string_drop(uintptr_t value) { str_release(value); }
static struct scalar_list *format_packet(uintptr_t address,int64_t count) {
 if(!count) { if(address) fail("absent format packet must be nil"); return NULL; }
 struct scalar_list *p=(void *)address;
 if(!p || p->refs!=2 || p->length!=count || p->capacity!=count) fail("format packet layout/ownership");
 (void)index_of(address); return p;
}
uintptr_t format_render(uintptr_t,uintptr_t,uintptr_t,uintptr_t,uintptr_t,uintptr_t,bool) __asm__("mehfn.fmtRender");
uintptr_t format_render(uintptr_t fmt,uintptr_t args,uintptr_t floats,uintptr_t strs,uintptr_t lists,uintptr_t maps,bool strip) {
 struct text *template=(void *)fmt;
 if(!template || (template->refs!=INT32_MAX && template->refs!=(format_mode==8 ? 1 : 2))) fail("format string ownership");
 if(strip!=((format_mode==3 || format_mode==5) ? !format_ansi : false)) { fprintf(stderr,"format mode=%u strip=%u ansi=%u\n",format_mode,(unsigned)strip,(unsigned)format_ansi); fail("format strip stack argument"); }
 ++format_calls;
 if(format_mode==1) {
  check_text(template,"scalar:{} {} {} {} {} {}");
  struct scalar_list *a=format_packet(args,12), *f=format_packet(floats,1), *s=format_packet(strs,2);
  const uint64_t words[]={1,format_flag,2,(uint64_t)format_signed,3,format_unsigned,4,0,5,0,5,1};
  if(memcmp(a->items,words,sizeof words)) fail("format scalar words/sign/indices");
  uint64_t bits=format_float_bits;
  if(f->items[0]!=bits) fail("format float32 rounding/widening");
  struct text *value=(void *)(uintptr_t)s->items[0]; check_text(value,"text");
  if(value->refs!=2) fail("format string list hold");
  value=(void *)(uintptr_t)s->items[1]; check_text(value,"text!"); if(value->refs!=2) fail("format owned error list hold");
  (void)format_packet(lists,0); (void)format_packet(maps,0);
 } else if(format_mode==2) {
  check_text(template,"collections:{} {} {} {}");
  struct scalar_list *a=format_packet(args,8), *l=format_packet(lists,2), *m=format_packet(maps,2);
  if(a->items[0]!=7 || a->items[2]!=8 || a->items[4]!=100 || a->items[6]!=101 ||
     a->items[1]!=a->items[3] || a->items[5]!=a->items[7]) fail("format collection kinds/identity");
  struct scalar_list *value=(void *)(uintptr_t)a->items[1]; struct test_map *map=(void *)(uintptr_t)a->items[5];
  if(!value || value->refs!=3 || value->length!=2 || value->items[0]!=1 || value->items[1]!=2 ||
     !map || map->refs!=3 || map->length!=1) fail("format collection lifetime/value");
  for(unsigned i=0;i<2;++i) { check_text((void *)(uintptr_t)l->items[i],"int64"); check_text((void *)(uintptr_t)m->items[i],"map:string:int64"); }
  (void)format_packet(floats,0); (void)format_packet(strs,0);
 } else if(format_mode==12) {
  check_text(template,"wide:{} {} {} {}"); struct scalar_list *a=format_packet(args,8), *f=format_packet(floats,2);
  const uint64_t words[]={2,128,3,256,4,0,4,1};
  if(memcmp(a->items,words,sizeof words) || f->items[0]!=UINT64_C(0x4170000010000000) || f->items[1]!=UINT64_C(0x4170000000000000))
   fail("format widened intermediates and explicit rounding");
  (void)format_packet(strs,0); (void)format_packet(lists,0); (void)format_packet(maps,0); } else if(format_mode==9 || format_mode==10 || format_mode==11) {
  check_text(template,"{} {}"); struct scalar_list *a=format_packet(args,4);
  if(a->items[2]!=2 || a->items[3]!=9) fail("format later argument evaluation");
  (void)format_packet(floats,0);
  if(format_mode==9) {
   struct scalar_list *s=format_packet(strs,1); struct text *value=(void *)(uintptr_t)s->items[0];
   if(a->items[0]!=5 || a->items[1] || value->refs!=1) fail("format replaced string lifetime");
   check_text(value,"text"); (void)format_packet(lists,0); (void)format_packet(maps,0);
  } else {
   (void)format_packet(strs,0);
   if(format_mode==10) {
    struct scalar_list *l=format_packet(lists,1), *value=(void *)(uintptr_t)a->items[1];
    if(a->items[0]!=7 || !value || value->refs!=1 || value->length!=1 || value->items[0]!=17) fail("format replaced list lifetime");
    (void)index_of(a->items[1]); check_text((void *)(uintptr_t)l->items[0],"int64"); (void)format_packet(maps,0);
   } else {
    struct scalar_list *m=format_packet(maps,1); struct test_map *value=(void *)(uintptr_t)a->items[1];
    if(a->items[0]!=100 || !value || value->refs!=1 || value->length!=1) fail("format replaced map lifetime");
    (void)index_of(a->items[1]); check_text((void *)(uintptr_t)m->items[0],"map:string:string"); (void)format_packet(lists,0);
   }
  } } else if(format_mode==6) {
  check_text(template,"{}"); struct scalar_list *a=(void *)args;
  if(!a || a->refs!=2 || a->length || a->capacity || a->items) fail("empty format argument list ABI");
  (void)index_of(args); (void)format_packet(floats,0); (void)format_packet(strs,0); (void)format_packet(lists,0); (void)format_packet(maps,0);
 } else {
  check_text(template,"{}"); struct scalar_list *a=format_packet(args,2);
  uint64_t wanted=(format_mode==3 || format_mode==8) ? 9 : format_mode==4 ? 31 : 17;
  if(a->items[0]!=2 || a->items[1]!=wanted) fail("format single scalar value");
  (void)format_packet(floats,0); (void)format_packet(strs,0); (void)format_packet(lists,0); (void)format_packet(maps,0);
 }
 str_release(fmt);
 list_release(args,0); list_release(floats,0); list_release(strs,(uintptr_t)format_string_drop);
 list_release(lists,(uintptr_t)format_string_drop); list_release(maps,(uintptr_t)format_string_drop);
 CLOBBER(); return make((const unsigned char *)"rendered",8,NULL,0);
}
static void format_output(const char *out,const char *err,unsigned writes) {
 if(format_lengths[0]!=strlen(out) || format_lengths[1]!=strlen(err) ||
    memcmp(format_out[0],out,strlen(out)) || memcmp(format_out[1],err,strlen(err)) || format_writes!=writes)
  fail("format stdout/stderr/newline bytes or write count");
 memset(format_lengths,0,sizeof format_lengths); format_writes=0;
}
static void format_abi_controls(void) {
 format_mode=0; format_calls=format_ansi_queries=0;
 struct text *value=FormatStatic(); check_text(value,"folded"); str_release((uintptr_t)value);
 format_output("\nplainescaped %\n","\nerr\ntrue",8);
 if(FormatShadow()!=43 || format_calls || format_ansi_queries) fail("literal format or callable shadow dispatch");
 struct text *input=(void *)make((const unsigned char *)"text",4,NULL,0);
 struct scalar_case { bool flag; int8_t signed_value; uint16_t unsigned_value; double floating; uint64_t bits; };
 const struct scalar_case cases[]={
  {true,-3,65535,1.0000000000000002,UINT64_C(0x3ff0000000000000)},
  {false,-128,0,-0.0,UINT64_C(0x8000000000000000)},
  {true,127,17,16777217.0,UINT64_C(0x4170000000000000)}
 };
 for(unsigned i=0;i<sizeof cases/sizeof cases[0];++i) {
  format_mode=1; format_flag=cases[i].flag; format_signed=cases[i].signed_value;
  format_unsigned=cases[i].unsigned_value; format_float_bits=cases[i].bits;
  value=FormatScalar(cases[i].flag,cases[i].signed_value,cases[i].unsigned_value,cases[i].floating,input);
  check_text(value,"rendered"); str_release((uintptr_t)value); if(input->refs!=1) fail("format borrowed text hold");
 }
 str_release((uintptr_t)input);
 format_mode=2; value=FormatCollections(); check_text(value,"rendered"); str_release((uintptr_t)value);
 input=(void *)make((const unsigned char *)"{}",2,NULL,0);
 for(unsigned ansi=0;ansi<2;++ansi) {
  format_ansi=ansi!=0; format_mode=3; FormatDynamic(input,9); format_output("rendered\n","",2);
  format_mode=4; FormatIgnored(input); format_output("","",0);
  format_mode=5; FormatSingle(); format_output("rendered\n","",2);
  if(input->refs!=1) fail("format borrowed template hold");
 }
 format_mode=6; value=FormatNoValues(input); check_text(value,"rendered"); str_release((uintptr_t)value);
 str_release((uintptr_t)input);
 format_mode=8; value=FormatTemplateLifetime(); check_text(value,"rendered"); str_release((uintptr_t)value);
 format_mode=9; value=FormatStringLifetime(); check_text(value,"rendered"); str_release((uintptr_t)value);
 format_mode=10; value=FormatListLifetime(); check_text(value,"rendered"); str_release((uintptr_t)value);
 format_mode=11; value=FormatMapLifetime(); check_text(value,"rendered"); str_release((uintptr_t)value);
 format_mode=12; value=FormatIntegerExpressions(); check_text(value,"rendered"); str_release((uintptr_t)value);
 if(format_calls!=16 || format_ansi_queries!=4) fail("format renderer/output dispatch count");
}

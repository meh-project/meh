extern uint64_t RecordFrames(int64_t,uint64_t) __asm__(OUTPUT_PREFIX "RecordFrames");
struct frame_name { struct output_string *text; uint64_t marker; };
extern struct frame_name RecordName(int64_t,uint64_t) __asm__(OUTPUT_PREFIX "RecordName");
extern uint64_t RecordNameRead(int64_t,struct frame_name) __asm__(OUTPUT_PREFIX "RecordNameRead");
extern int64_t RecordXML(int64_t,struct output_bytes *,bool) __asm__(OUTPUT_PREFIX "RecordXML");
struct frame_names { struct frame_name name; uint64_t first,second; bool ok; };
extern struct frame_names RecordNames(int64_t,uint64_t) __asm__(OUTPUT_PREFIX "RecordNames");
void output_records(void) {
 void *volatile frame=__builtin_frame_address(0);(void)frame;
 /* Numeric values resembling old stack addresses must never be relocated. */
 uint64_t marker=limit ? moving_top-64 : UINT64_C(0xfedcba9876543210);
 if(RecordFrames(40,marker)) fail("managed record result lanes, nested copy or scalar preservation");
#ifndef OUTPUT_LLVM_CONTROL
 /* The native exports use public SysV records; the LLVM helper emits private records. */
 struct frame_name value=RecordName(40,marker);
 if(value.marker!=marker || !value.text || value.text->refs!=1 || value.text->length!=6 || memcmp(value.text->data,"public",6)) fail("single record C result or ownership");
 if(RecordNameRead(40,value)!=marker || value.text->refs!=1) fail("borrowed C record argument or ownership");
 string_release((uintptr_t)value.text);
 struct frame_names names=RecordNames(40,marker);
 if(!names.ok || names.first!=marker || names.second!=marker+1 || names.name.marker!=marker || names.name.text->refs!=1 || names.name.text->length!=6 || memcmp(names.name.text->data,"public",6)) fail("C multiple record results or ownership");
 string_release((uintptr_t)names.name.text);
#endif
 static const char *xml[]={"<r a=\"v\">text</r>","<r a=\"v"};
 for(unsigned i=0;i<2;++i) {
  struct output_bytes *data=bytes_new((int64_t)strlen(xml[i]));memcpy(data->items,xml[i],strlen(xml[i]));
  if(RecordXML(40,data,i==0)) fail("XML record/error results or decoder lifetime");
 }
}

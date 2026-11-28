#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: macho_unwind_info_test.sh COMPILER}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
[ "$(uname -s):$(uname -m)" = Darwin:arm64 ] || exit 0
tmp=$(mktemp -d "${TMPDIR:-/tmp/meh-build}/meh-macho-unwind-info.XXXXXX")
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Mach-O unwind info artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
. "$root/tests/object/source_groups.sh"
source_macho_unwind_info=$(object_test_source "$root/tests/object/macho_unwind_info.meh" "$tmp/source-macho_unwind_info")
source_macho_unwind_reader=$(object_test_source "$root/tests/object/macho_unwind_reader.meh" "$tmp/source-macho_unwind_reader")
cat > "$tmp/reference.s" <<'EOF'
.text
.globl _frame, _leaf, _dwarf
.p2align 2
_frame:
.cfi_startproc
 stp x29, x30, [sp, #-16]!
 mov x29, sp
.cfi_def_cfa w29, 16
.cfi_offset w30, -8
.cfi_offset w29, -16
 ldp x29, x30, [sp], #16
 ret
.cfi_endproc
_dwarf:
.cfi_startproc
 stp x29, x30, [sp, #-16]!
.cfi_def_cfa_offset 16
.cfi_offset w29, -16
.cfi_offset w30, -8
 mov x29, sp
.cfi_def_cfa w29, 16
 ldp x29, x30, [sp], #16
 ret
.cfi_endproc
_leaf:
.cfi_startproc
 ret
.cfi_endproc
.subsections_via_symbols
EOF
/usr/bin/clang -target arm64-apple-macos15 -c "$tmp/reference.s" -o "$tmp/reference.o"
sdk=$(/usr/bin/xcrun --sdk macosx --show-sdk-path)
/usr/bin/ld -arch arm64 -platform_version macos 15.0 15.0 -syslibroot "$sdk" -lSystem -dylib -o "$tmp/reference.dylib" "$tmp/reference.o"
# This decoder uses the platform ABI structs, supports Apple's compressed
# pages as an independent control, and performs actual address lookups.
cat > "$tmp/probe.c" <<'EOF'
#include <assert.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <mach-o/compact_unwind_encoding.h>
#include <mach-o/loader.h>
#include <mach-o/nlist.h>
static unsigned char *data;
static size_t size;
static void *at(size_t offset, size_t count) {
 assert(offset <= size && count <= size-offset); return data+offset;
}
static void load(const char *path) {
 FILE *f=fopen(path,"rb"); assert(f); assert(!fseek(f,0,SEEK_END));
 long n=ftell(f); assert(n>=0); rewind(f); size=(size_t)n;
 data=malloc(size?size:1); assert(data); assert(fread(data,1,size,f)==size); assert(!fclose(f));
}
static struct unwind_info_section_header *header(void) {
 struct unwind_info_section_header *h=at(0,sizeof(*h)); assert(h->version==UNWIND_SECTION_VERSION);
 assert(h->personalityArrayCount<=3 && h->indexCount>=1);
 at(h->personalityArraySectionOffset,h->personalityArrayCount*4);
 at(h->commonEncodingsArraySectionOffset,h->commonEncodingsArrayCount*4);
 at(h->indexSectionOffset,h->indexCount*sizeof(struct unwind_info_section_header_index_entry)); return h;
}
static uint32_t lookup(uint32_t pc) {
 struct unwind_info_section_header *h=header();
 struct unwind_info_section_header_index_entry *index=at(h->indexSectionOffset,h->indexCount*sizeof(*index));
 if(pc<index[0].functionOffset || pc>=index[h->indexCount-1].functionOffset) return 0;
 unsigned p=0; while(p+1<h->indexCount && index[p+1].functionOffset<=pc) ++p;
 size_t page=index[p].secondLevelPagesSectionOffset;
 uint32_t kind=*(uint32_t *)at(page,4), encoding=0;
 if(kind==UNWIND_SECOND_LEVEL_REGULAR) {
  struct unwind_info_regular_second_level_page_header *ph=at(page,sizeof(*ph));
  assert(ph->entryCount && ph->entryCount<=511);
  struct unwind_info_regular_second_level_entry *e=at(page+ph->entryPageOffset,ph->entryCount*sizeof(*e));
  assert(e[0].functionOffset==index[p].functionOffset);
  for(unsigned i=0;i<ph->entryCount;++i) {
   if(i) assert(e[i-1].functionOffset<e[i].functionOffset);
   assert(e[i].functionOffset<index[p+1].functionOffset);
   if(e[i].functionOffset<=pc) encoding=e[i].encoding;
  }
 } else {
  assert(kind==UNWIND_SECOND_LEVEL_COMPRESSED);
  struct unwind_info_compressed_second_level_page_header *ph=at(page,sizeof(*ph));
  uint32_t *e=at(page+ph->entryPageOffset,ph->entryCount*4); unsigned ei=0;
  for(unsigned i=0;i<ph->entryCount;++i) if(index[p].functionOffset+UNWIND_INFO_COMPRESSED_ENTRY_FUNC_OFFSET(e[i])<=pc) ei=UNWIND_INFO_COMPRESSED_ENTRY_ENCODING_INDEX(e[i]);
  if(ei<h->commonEncodingsArrayCount) encoding=((uint32_t *)at(h->commonEncodingsArraySectionOffset,h->commonEncodingsArrayCount*4))[ei];
  else { ei-=h->commonEncodingsArrayCount; assert(ei<ph->encodingsCount); encoding=((uint32_t *)at(page+ph->encodingsPageOffset,ph->encodingsCount*4))[ei]; }
 }
 return encoding;
}
static void reference(void) {
 struct mach_header_64 *mh=at(0,sizeof(*mh)); assert(mh->magic==MH_MAGIC_64);
 size_t offset=sizeof(*mh), unwind=0, bytes=0; uint64_t base=0, frame=0, leaf=0, dwarf=0;
 struct symtab_command *symbols=NULL;
 for(unsigned c=0;c<mh->ncmds;++c) {
  struct load_command *lc=at(offset,sizeof(*lc)); at(offset,lc->cmdsize);
  if(lc->cmd==LC_SEGMENT_64) {
   struct segment_command_64 *seg=at(offset,sizeof(*seg));
   struct section_64 *sec=at(offset+sizeof(*seg),seg->nsects*sizeof(*sec));
   if(!strcmp(seg->segname,"__TEXT")) base=seg->vmaddr;
   for(unsigned s=0;s<seg->nsects;++s) if(!strcmp(sec[s].sectname,"__unwind_info")) { unwind=sec[s].offset; bytes=sec[s].size; }
  }
  if(lc->cmd==LC_SYMTAB) symbols=at(offset,sizeof(*symbols)); offset+=lc->cmdsize;
 }
 assert(symbols && unwind && bytes);
 struct nlist_64 *n=at(symbols->symoff,symbols->nsyms*sizeof(*n));
 char *strings=at(symbols->stroff,symbols->strsize);
 for(unsigned i=0;i<symbols->nsyms;++i) {
  assert(n[i].n_un.n_strx<symbols->strsize);
  if(!strcmp(strings+n[i].n_un.n_strx,"_frame")) frame=n[i].n_value;
  if(!strcmp(strings+n[i].n_un.n_strx,"_leaf")) leaf=n[i].n_value;
  if(!strcmp(strings+n[i].n_un.n_strx,"_dwarf")) dwarf=n[i].n_value;
 }
 data=at(unwind,bytes); size=bytes;
 assert(frame && leaf && lookup(frame-base)==UNWIND_ARM64_MODE_FRAME);
 assert(lookup(leaf-base)==UNWIND_ARM64_MODE_FRAMELESS);
 assert(dwarf && (lookup(dwarf-base)&UNWIND_ARM64_MODE_MASK)==UNWIND_ARM64_MODE_DWARF);
}
static uint32_t row_start(struct unwind_info_section_header_index_entry *ix,unsigned p,unsigned i) {
 size_t page=ix[p].secondLevelPagesSectionOffset; uint32_t kind=*(uint32_t *)at(page,4);
 struct unwind_info_regular_second_level_page_header *h=at(page,sizeof(*h));
 if(kind==UNWIND_SECOND_LEVEL_REGULAR) {
  struct unwind_info_regular_second_level_entry *rows=at(page+h->entryPageOffset,h->entryCount*sizeof(*rows));
  return rows[i].functionOffset;
 }
 assert(kind==UNWIND_SECOND_LEVEL_COMPRESSED);
 uint32_t *rows=at(page+h->entryPageOffset,h->entryCount*4);
 return ix[p].functionOffset+UNWIND_INFO_COMPRESSED_ENTRY_FUNC_OFFSET(rows[i]);
}
static void print_rows(void) {
 if(!size) { puts("H 0 0 0 0 0"); return; }
 struct unwind_info_section_header *h=header();
 struct unwind_info_section_header_index_entry *ix=at(h->indexSectionOffset,h->indexCount*sizeof(*ix));
 unsigned total=0;
 for(unsigned p=0;p+1<h->indexCount;++p) {
  struct unwind_info_regular_second_level_page_header *page=at(ix[p].secondLevelPagesSectionOffset,sizeof(*page)); total+=page->entryCount;
 }
 printf("H %u %u %u %u %u\n",h->version,h->commonEncodingsArrayCount,h->personalityArrayCount,h->indexCount-1,total);
 uint32_t *common=at(h->commonEncodingsArraySectionOffset,h->commonEncodingsArrayCount*4);
 for(unsigned i=0;i<h->commonEncodingsArrayCount;++i) printf("C %u %u\n",i,common[i]);
 uint32_t *personalities=at(h->personalityArraySectionOffset,h->personalityArrayCount*4);
 for(unsigned i=0;i<h->personalityArrayCount;++i) printf("P %u %u\n",i,personalities[i]);
 for(unsigned p=0;p+1<h->indexCount;++p) {
  uint32_t kind=*(uint32_t *)at(ix[p].secondLevelPagesSectionOffset,4);
  printf("I %u %u %u %u\n",p,kind,ix[p].functionOffset,ix[p+1].functionOffset);
 }
 for(unsigned p=0;p+1<h->indexCount;++p) {
  struct unwind_info_regular_second_level_page_header *page=at(ix[p].secondLevelPagesSectionOffset,sizeof(*page));
  size_t nlsda=(ix[p+1].lsdaIndexArraySectionOffset-ix[p].lsdaIndexArraySectionOffset)/8;
  struct unwind_info_section_header_lsda_index_entry *lsda=at(ix[p].lsdaIndexArraySectionOffset,nlsda*sizeof(*lsda));
  for(unsigned i=0;i<page->entryCount;++i) {
   uint32_t start=row_start(ix,p,i),end=i+1<page->entryCount?row_start(ix,p,i+1):ix[p+1].functionOffset;
   uint32_t encoding=lookup(start),value=0; int found=0;
   for(size_t l=0;l<nlsda;++l) if(lsda[l].functionOffset==start) { value=lsda[l].lsdaOffset; found=1; }
   assert(((encoding&UNWIND_HAS_LSDA)!=0)==found);
   printf("R %u %u %u %u %u %u\n",start,end,encoding,(encoding&UNWIND_PERSONALITY_MASK)>>28,value,p);
  }
 }
}
int main(int argc, char **argv) {
 assert(argc==3); load(argv[1]); const char *mode=argv[2];
 if(!strcmp(mode,"reference")) { reference(); return 0; }
 if(!strcmp(mode,"extract")) { reference(); assert(fwrite(data,1,size,stdout)==size); return 0; }
 if(!strcmp(mode,"rows")) { print_rows(); return 0; }
 if(!strcmp(mode,"empty")) { assert(size==0); return 0; }
 struct unwind_info_section_header *h=header();
 struct unwind_info_section_header_index_entry *ix=at(h->indexSectionOffset,h->indexCount*sizeof(*ix));
 assert(ix[h->indexCount-1].secondLevelPagesSectionOffset==0);
 if(!strcmp(mode,"gaps")) {
  assert(lookup(4095)==0 && lookup(4096)==0x04000000 && lookup(4111)==0x04000000);
  assert(lookup(4112)==0 && lookup(4127)==0 && lookup(4128)==0x02001001);
  assert(lookup(4136)==0 && lookup(8191)==0 && lookup(8192)==0x030000ff && lookup(8196)==0);
 } else if(!strcmp(mode,"limit")) {
  assert(lookup(0xfffffff8)==0x03000000 && lookup(0xfffffffb)==0x03000000 && lookup(0xfffffffc)==0);
 } else if(!strcmp(mode,"continuation")) {
  assert(lookup(0)==0x84000f1f && lookup(4)==0);
 } else if(!strcmp(mode,"stop")) {
  assert(lookup(4099)==0x02000000 && lookup(4100)==0 && lookup(4104)==0);
 } else {
  unsigned count=(unsigned)strtoul(mode,NULL,10), pages=(count+510)/511;
  assert(h->indexCount==pages+1 && h->personalityArrayCount==3);
  uint32_t *personalities=at(h->personalityArraySectionOffset,12);
  for(unsigned i=0;i<3;++i) assert(personalities[i]==32768+i*8);
  unsigned lsdas=0;
  for(unsigned i=0;i<count;++i) {
   uint32_t expected=0x04000000|(i&31);
   if(i%17==0) expected|=UNWIND_HAS_LSDA|((i%3+1)<<28);
   assert(lookup(4096+i*16)==expected && lookup(4111+i*16)==expected);
  }
  for(unsigned p=0;p<pages;++p) {
   assert(ix[p+1].lsdaIndexArraySectionOffset>=ix[p].lsdaIndexArraySectionOffset);
   size_t bytes=ix[p+1].lsdaIndexArraySectionOffset-ix[p].lsdaIndexArraySectionOffset;
   assert(bytes%sizeof(struct unwind_info_section_header_lsda_index_entry)==0);
   struct unwind_info_section_header_lsda_index_entry *lsda=at(ix[p].lsdaIndexArraySectionOffset,bytes);
   for(size_t i=0;i<bytes/sizeof(*lsda);++i) {
    unsigned ordinal=(lsda[i].functionOffset-4096)/16;
    assert(ordinal<count && ordinal%17==0 && lsda[i].lsdaOffset==65536+ordinal);
    assert(lsda[i].functionOffset>=ix[p].functionOffset && lsda[i].functionOffset<ix[p+1].functionOffset);
    ++lsdas;
   }
  }
  assert(lsdas==(count+16)/17 && lookup(4096+count*16)==0);
 }
 return 0;
}
EOF
/usr/bin/clang -Wall -Wextra -Werror "$tmp/probe.c" -o "$tmp/probe"
"$tmp/probe" "$tmp/reference.dylib" reference
"$tmp/probe" "$tmp/reference.dylib" extract > "$tmp/reference.bin"
ruby "$root/tests/object/macho_unwind_reader/fixtures.rb" "$tmp"
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/expected-leaks"
for backend in direct llvm; do
 selected_backend=
 [ "$backend" != llvm ] || selected_backend=llvm
 env MEH_BACKEND="$selected_backend" MEH_CACHE_DIR="$tmp/cache" "$compiler" build "$source_macho_unwind_info" --stdlib "$root/stdlib" --runtime full --static-runtime --static-stdlib --strip always -o "$tmp/test.$backend"
 MEH_MACHO_UNWIND_DIR="$tmp" "$tmp/test.$backend"
 for mode in empty 1 510 511 512 1022 gaps limit continuation stop; do "$tmp/probe" "$tmp/$mode.bin" "$mode"; done
 env MEH_BACKEND="$selected_backend" MEH_CACHE_DIR="$tmp/cache" "$compiler" build "$source_macho_unwind_reader" --stdlib "$root/stdlib" --runtime full --static-runtime --static-stdlib -o "$tmp/reader.$backend"
 for mode in empty 1 510 511 512 1022 gaps limit continuation stop reference; do
  "$tmp/probe" "$tmp/$mode.bin" rows > "$tmp/expected"
  MEH_LEAK=1 "$tmp/reader.$backend" "$tmp/$mode.bin" > "$tmp/actual" 2> "$tmp/leaks"
  cmp "$tmp/expected" "$tmp/actual"; cmp "$tmp/expected-leaks" "$tmp/leaks"
 done
 MEH_LEAK=1 "$tmp/reader.$backend" "$tmp/reference.dylib" > "$tmp/actual" 2> "$tmp/leaks"
 cmp "$tmp/expected" "$tmp/actual"; cmp "$tmp/expected-leaks" "$tmp/leaks"
 while IFS= read -r mode; do
  "$tmp/probe" "$tmp/$mode.bin" rows > "$tmp/expected"
  MEH_LEAK=1 "$tmp/reader.$backend" "$tmp/$mode.bin" > "$tmp/actual" 2> "$tmp/leaks"
  cmp "$tmp/expected" "$tmp/actual"; cmp "$tmp/expected-leaks" "$tmp/leaks"
 done < "$tmp/reader-fixtures"
 MEH_LEAK=1 "$tmp/reader.$backend" "$tmp"/bad-*.bin > "$tmp/rejections" 2> "$tmp/leaks"
 cmp "$tmp/expected-leaks" "$tmp/leaks"
 printf 'Mach-O unwind table: %s passed\n' "$backend"
done

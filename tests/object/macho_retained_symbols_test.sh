#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: macho_retained_symbols_test.sh COMPILER}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
[ "$(uname -s):$(uname -m)" = Darwin:arm64 ] || exit 0
tmp=$(mktemp -d /tmp/meh-retained-symbols.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Retained symbol artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
. "$root/tests/object/source_groups.sh"
source_macho_retained_symbols=$(object_test_source "$root/tests/object/macho_retained_symbols.meh" "$tmp/source-macho_retained_symbols")
cat > "$tmp/body.s" <<'EOF'
.data
.p2align 3
.globl _pid_slot, _weak_slot, _hidden_slot, _optional_slot
.no_dead_strip _pid_slot, _weak_slot, _hidden_slot, _optional_slot
.weak_reference _meh_retained_missing
_pid_slot: .quad _getpid
_weak_slot: .quad _provided
_hidden_slot: .quad _hidden
_optional_slot: .quad _meh_retained_missing
.section __TEXT,__code,regular,pure_instructions
.p2align 2
.globl _entry, _public, _private, _weak, _hidden, _dead
.private_extern _private, _dead
.weak_definition _weak
.weak_def_can_be_hidden _hidden
_entry:
 bl _public
 mov x16, #1
 svc #0x80
_public:
 stp x29, x30, [sp, #-32]!
 stp x20, x19, [sp, #16]
 mov x29, sp
 bl _private
 mov w19, w0
 bl local_helper
 add w0, w0, w19
 ldp x20, x19, [sp, #16]
 ldp x29, x30, [sp], #32
 ret
_private: mov w0, #35
 ret
_weak: mov w0, #9
 ret
_hidden: mov w0, #11
 ret
local_helper: mov w0, #7
 ret
_dead: ret
.globl _absolute, _common
.no_dead_strip _absolute, _common
.set _absolute, 19
.comm _common,8,3
.subsections_via_symbols
EOF
cat > "$tmp/provider.s" <<'EOF'
.text
.globl _provided
.weak_definition _provided
_provided: mov w0, #7
 ret
.subsections_via_symbols
EOF
/usr/bin/clang --target=arm64-apple-macos15 -c "$tmp/body.s" -o "$tmp/body.o"
/usr/bin/clang --target=arm64-apple-macos15 -c "$tmp/provider.s" -o "$tmp/provider.o"
sdk=$(/usr/bin/xcrun --sdk macosx --show-sdk-path)
/usr/bin/ld -arch arm64 -platform_version macos 15.0 15.0 -syslibroot "$sdk" -lSystem -dylib -install_name "$tmp/provider.dylib" "$tmp/provider.o" -o "$tmp/provider.dylib"
cat > "$tmp/probe.c" <<'EOF'
#include <assert.h>
#include <dlfcn.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <mach-o/loader.h>
#include <mach-o/nlist.h>
static unsigned char *bytes; static size_t size;
static void *at(size_t offset,size_t count) { assert(offset<=size && count<=size-offset); return bytes+offset; }
static struct nlist_64 *symbols; static size_t symbol_count; static char *strings; static size_t string_size;
static struct nlist_64 *find(const char *name) {
 for(size_t i=0;i<symbol_count;++i) if(!strcmp(strings+symbols[i].n_un.n_strx,name)) return symbols+i;
 return NULL;
}
int main(int argc,char **argv) {
 assert(argc==5); unsigned policy=(unsigned)atoi(argv[2]); int live=atoi(argv[3]), executable=atoi(argv[4]);
 FILE *f=fopen(argv[1],"rb"); assert(f); fseek(f,0,SEEK_END); size=(size_t)ftell(f); rewind(f); bytes=malloc(size); assert(bytes && fread(bytes,1,size,f)==size); fclose(f);
 struct mach_header_64 *h=at(0,sizeof(*h)); assert(h->magic==MH_MAGIC_64);
 struct symtab_command *st=NULL; struct dysymtab_command *dt=NULL;
 struct section_64 *sections[255]; size_t section_count=0, offset=sizeof(*h);
 for(unsigned i=0;i<h->ncmds;++i) {
  struct load_command *lc=at(offset,sizeof(*lc)); at(offset,lc->cmdsize);
  if(lc->cmd==LC_SYMTAB) st=at(offset,sizeof(*st));
  if(lc->cmd==LC_DYSYMTAB) dt=at(offset,sizeof(*dt));
  if(lc->cmd==LC_SEGMENT_64) {
   struct segment_command_64 *seg=at(offset,sizeof(*seg)); struct section_64 *s=at(offset+sizeof(*seg),seg->nsects*sizeof(*s));
   for(unsigned j=0;j<seg->nsects;++j) { assert(section_count<255); sections[section_count++]=s+j; }
  }
  offset+=lc->cmdsize;
 }
 if(!policy) { assert(!st && !dt); } else {
  assert(st && dt); symbol_count=st->nsyms; symbols=at(st->symoff,symbol_count*sizeof(*symbols)); strings=at(st->stroff,st->strsize); string_size=st->strsize;
  assert(dt->ilocalsym==0 && dt->iextdefsym==dt->nlocalsym && dt->iundefsym==dt->nlocalsym+dt->nextdefsym && dt->iundefsym+dt->nundefsym==symbol_count);
  for(size_t i=0;i<symbol_count;++i) {
   assert(symbols[i].n_un.n_strx<string_size && memchr(strings+symbols[i].n_un.n_strx,0,string_size-symbols[i].n_un.n_strx));
   unsigned type=symbols[i].n_type&N_TYPE;
   if(type==N_SECT) { assert(symbols[i].n_sect && symbols[i].n_sect<=section_count); struct section_64 *s=sections[symbols[i].n_sect-1]; assert(symbols[i].n_value>=s->addr && symbols[i].n_value-s->addr<=s->size); }
   if(i<dt->nlocalsym) assert(!(symbols[i].n_type&N_EXT));
   else { assert(symbols[i].n_type&N_EXT); if(i>dt->iextdefsym && i!=dt->iundefsym) assert(strcmp(strings+symbols[i-1].n_un.n_strx,strings+symbols[i].n_un.n_strx)<=0); }
  }
  assert(find("_public") && find("_entry") && find("_absolute") && find("_absolute")->n_value==19);
  assert(find("_indirect_alias")->n_value==find("_public")->n_value);
  if(executable && live) assert(!find("_absolute_alias")); else assert(find("_absolute_alias")->n_value==19);
  assert(find("_common_alias") && find("_common"));
  assert(find("_common_alias")->n_value==find("_common")->n_value && find("_common_alias")->n_sect==find("_common")->n_sect);
  assert(find("_getpid")->n_desc==(1<<8)); assert(find("_provided")->n_desc==((2<<8)|N_REF_TO_WEAK));
  assert(find("_meh_retained_missing")->n_desc==((DYNAMIC_LOOKUP_ORDINAL<<8)|N_WEAK_REF));
  if(policy==2) {
   assert(find("_private") && find("_hidden") && find("local_helper") && find("local_absolute"));
   assert(find("_private")->n_type==(N_SECT|N_PEXT) && find("_hidden")->n_type==(N_SECT|N_PEXT) && find("_hidden")->n_desc==N_WEAK_DEF);
   assert(find("_private_alias")->n_value==find("_public")->n_value && !(find("_private_alias")->n_type&N_EXT));
   assert(find("local_absolute")->n_type==N_ABS && find("local_absolute")->n_value==23);
   assert((find("_dead")!=NULL)==!live); assert((find("unused_absolute")!=NULL)==!live);
  } else assert(!find("_private") && !find("_hidden") && !find("local_helper") && !find("_private_alias") && !find("local_absolute"));
 }
 if(!executable) {
  void *handle=dlopen(argv[1],RTLD_NOW|RTLD_LOCAL); if(!handle) { fprintf(stderr,"%s\n",dlerror()); return 1; }
  int (*public_fn)(void)=(void *)dlsym(handle,"public"); assert(public_fn && public_fn()==42);
  int (**provided)(void)=dlsym(handle,"weak_slot"); assert(provided && *provided && (*provided)()==7);
  void **optional=dlsym(handle,"optional_slot"); assert(optional && !*optional);
  uint64_t *absolute=dlsym(handle,"local_abs_ref"); assert(absolute && *absolute==23);
  assert(dlsym(handle,"indirect_alias")==public_fn && (uintptr_t)dlsym(handle,"absolute_alias")==19);
  assert(!dlclose(handle));
 }
 free(bytes); return 0;
}
EOF
/usr/bin/clang -Wall -Wextra -Werror "$tmp/probe.c" -o "$tmp/probe"
for backend in '' llvm; do
 MEH_BACKEND="$backend" MEH_CACHE_DIR="$tmp/cache" "$compiler" build "$source_macho_retained_symbols" --stdlib "$root/stdlib" --runtime full --static-runtime --static-stdlib --strip always -o "$tmp/generator"
 MEH_RETAINED_DIR="$tmp" "$tmp/generator"
 for kind in dylib exe; do
  executable=0; [ "$kind" != exe ] || executable=1
  for mode in full live; do
   live=0; [ "$mode" != live ] || live=1
   for policy in 0 1 2; do
    image="$tmp/$kind.$mode.$policy"
    /usr/bin/codesign -s - -f "$image"
    /usr/bin/dyld_info -validate_only "$image"
    "$tmp/probe" "$image" "$policy" "$live" "$executable"
    if [ "$kind" = exe ]; then chmod +x "$image"; status=0; "$image" || status=$?; [ "$status" = 42 ]; fi
   done
  done
 done
done

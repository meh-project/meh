#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: macho_image_symbols_test.sh COMPILER}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
[ "$(uname -s):$(uname -m)" = Darwin:arm64 ] || exit 0
tmp=$(mktemp -d /tmp/meh-image-symbols.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Image symbol artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
. "$root/tests/object/source_groups.sh"
source_macho_image_symbols=$(object_test_source "$root/tests/object/macho_image_symbols.meh" "$tmp/source-macho_image_symbols")
cat > "$tmp/probe.c" <<'EOF'
#include <assert.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <dlfcn.h>
#include <mach-o/nlist.h>
#include <mach-o/stab.h>
struct expected { const char *name; unsigned type, section, descriptor; uint64_t value; };
static void *load(const char *path,size_t *size) {
 FILE *f=fopen(path,"rb"); assert(f); assert(!fseek(f,0,SEEK_END)); long n=ftell(f); assert(n>=0); rewind(f);
 *size=(size_t)n; void *p=malloc(*size?*size:1); assert(p); assert(fread(p,1,*size,f)==*size); assert(!fclose(f)); return p;
}
int main(int argc,char **argv) {
 if(argc==2) {
  void *h=dlopen(argv[1],RTLD_NOW|RTLD_LOCAL); if(!h) { fprintf(stderr,"%s\n",dlerror()); return 1; }
  int (*answer)(void)=(void *)dlsym(h,"answer"); void **pointers=dlsym(h,"pointers");
  assert(answer && pointers && answer()==42);
  for(unsigned i=0;i<20000;++i) assert(pointers[i]==(void *)answer);
  assert(!dlclose(h)); return 0;
 }
 assert(argc==3); size_t bytes, count;
 struct nlist_64 *s=load(argv[1],&count); char *strings=load(argv[2],&bytes);
 const uint64_t high=UINT64_C(0x8000000000000000);
 struct expected expected[]={
  {"same",N_SECT,1,0,0x1004}, {"source.meh",N_SO,0,0,0}, {"same",N_SECT,1,0,0x1008},
  {"_alpha",N_FUN,1,0,0x1000}, {"",N_FUN,0,0,16}, {"_local_abs",N_ABS,0,0,high},
  {"source.o",N_OSO,0,0,UINT64_C(0x1234567890)},
  {"_absolute",N_ABS|N_EXT,0,0,UINT64_MAX}, {"_alias",N_INDR|N_EXT,0,0,0},
  {"_alpha",N_SECT|N_EXT,1,0,0x1000}, {"_private",N_SECT|N_EXT|N_PEXT,2,0,high},
  {"_zeta",N_SECT|N_EXT,2,N_WEAK_DEF,high+4},
  {"_a_import",N_UNDF|N_EXT,0,(DYNAMIC_LOOKUP_ORDINAL<<8)|N_WEAK_REF,0},
  {"_exec",N_UNDF|N_EXT,0,EXECUTABLE_ORDINAL<<8,0}, {"_self",N_UNDF|N_EXT,0,0,0},
  {"_z_import",N_UNDF|N_EXT,0,1<<8,0}
 };
 assert(count==sizeof(expected)/sizeof(expected[0])*sizeof(*s)); assert(bytes && !strings[0] && !strings[bytes-1]);
 for(size_t i=0;i<sizeof(expected)/sizeof(expected[0]);++i) {
  assert(s[i].n_un.n_strx<bytes && memchr(strings+s[i].n_un.n_strx,0,bytes-s[i].n_un.n_strx));
  assert(!strcmp(strings+s[i].n_un.n_strx,expected[i].name));
  assert(s[i].n_type==expected[i].type && s[i].n_sect==expected[i].section && s[i].n_desc==expected[i].descriptor);
  if((s[i].n_type&N_TYPE)==N_INDR && !(s[i].n_type&N_STAB)) {
   assert(s[i].n_value<bytes && !strcmp(strings+s[i].n_value,"_alpha"));
  } else assert(s[i].n_value==expected[i].value);
 }
 assert(s[0].n_un.n_strx==s[2].n_un.n_strx);
 assert(s[3].n_un.n_strx==s[9].n_un.n_strx && s[8].n_value==s[9].n_un.n_strx);
 free(strings); free(s); return 0;
}
EOF
/usr/bin/clang -Wall -Wextra -Werror "$tmp/probe.c" -o "$tmp/probe"
for backend in '' llvm; do
 MEH_BACKEND="$backend" MEH_CACHE_DIR="$tmp/cache" "$compiler" build "$source_macho_image_symbols" --stdlib "$root/stdlib" --runtime full --static-runtime --static-stdlib --strip always -o "$tmp/test"
 MEH_IMAGE_SYMBOL_DIR="$tmp" "$tmp/test"
 "$tmp/probe" "$tmp/symbols.bin" "$tmp/strings.bin"
 for table in full empty; do
  for kind in executable dylib; do
   source="$tmp/$kind.$table.image"
   /usr/bin/otool -l "$source" > "$tmp/commands"
   [ "$(grep -c 'cmd LC_SYMTAB$' "$tmp/commands")" = 1 ]
   [ "$(grep -c 'cmd LC_DYSYMTAB$' "$tmp/commands")" = 1 ]
   if [ "$table" = full ]; then
    /usr/bin/nm -ap "$source" > "$tmp/names"
    grep -q '_scratch$' "$tmp/names"
    grep -q 'symbol-fixture.meh$' "$tmp/names"
   fi
   for mode in original debug all; do
    image="$tmp/processed.image"; cp "$source" "$image"
    case "$mode" in debug) /usr/bin/strip -S "$image" ;; all) /usr/bin/strip "$image" ;; esac
    /usr/bin/codesign -s - -f "$image"
    /usr/bin/codesign --verify --strict "$image"
    /usr/bin/dyld_info -validate_only "$image"
    if [ "$kind" = executable ]; then
     chmod +x "$image"; status=0; "$image" || status=$?
     [ "$status" = 23 ] || { printf 'symbol executable returned %s\n' "$status" >&2; exit 1; }
    else "$tmp/probe" "$image"; fi
    if [ "$table:$mode" = full:debug ]; then
     /usr/bin/nm -ap "$image" > "$tmp/names"
     grep -q '_scratch$' "$tmp/names"
     if grep -q 'symbol-fixture.meh$' "$tmp/names"; then echo 'debug stripping retained STABS' >&2; exit 1; fi
    fi
   done
  done
 done
done

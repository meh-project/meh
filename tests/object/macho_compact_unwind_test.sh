#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: macho_compact_unwind_test.sh COMPILER}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
[ "$(uname -s):$(uname -m)" = Darwin:arm64 ] || exit 0
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-macho-compact-unwind.XXXXXX")
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Mach-O compact unwind artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
. "$root/tests/object/source_groups.sh"
source_macho_eh_fixture=$(object_test_source "$root/tests/object/macho_eh_fixture.meh" "$tmp/source-macho_eh_fixture")
cat > "$tmp/body.s" <<'EOF'
.text
.globl _outer, _inner, _dead
.private_extern _dead
.p2align 2
_outer:
.cfi_startproc
 stp x29, x30, [sp, #-16]!
 mov x29, sp
.cfi_def_cfa w29, 16
.cfi_offset w30, -8
.cfi_offset w29, -16
 bl _inner
 ldp x29, x30, [sp], #16
 ret
.cfi_endproc
_inner:
.cfi_startproc
 stp x20, x19, [sp, #-32]!
 stp x29, x30, [sp, #16]
 add x29, sp, #16
.cfi_def_cfa w29, 16
.cfi_offset w30, -8
.cfi_offset w29, -16
.cfi_offset w19, -24
.cfi_offset w20, -32
 blr x0
 mov w0, #42
 ldp x29, x30, [sp, #16]
 ldp x20, x19, [sp], #32
 ret
.cfi_endproc
_dead:
.cfi_startproc
 ret
.cfi_endproc
.subsections_via_symbols
EOF
cat > "$tmp/manual.s" <<'EOF'
.text
.globl _manual, _manual_end
_manual:
 nop
 nop
 ret
_manual_end:
.subsections_via_symbols
EOF
cat > "$tmp/manual-info.s" <<'EOF'
.section __LD,__compact_unwind,regular,debug
.p2align 3
.quad _manual
.long 4,0x02000000
.quad 0,0
.quad _manual+4
.long 4,0x82000000
.quad 0,0
.quad _manual_end-4
.long 4,0x82000000
.quad 0,0
.subsections_via_symbols
EOF
cat > "$tmp/probe.c" <<'EOF'
#include <assert.h>
#include <dlfcn.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <unwind.h>
#include <mach-o/loader.h>
static uintptr_t outer_address, inner_address;
static unsigned visited;
static _Unwind_Reason_Code visit(struct _Unwind_Context *context, void *argument) {
 (void)argument; uintptr_t ip=_Unwind_GetIP(context);
 if(ip>outer_address && ip<outer_address+24) visited|=1;
 if(ip>inner_address && ip<inner_address+40) visited|=2;
 return _URC_NO_REASON;
}
static void capture(void) { _Unwind_Backtrace(visit,NULL); }
static uint32_t read32(const void *p) { uint32_t v; memcpy(&v,p,sizeof(v)); return v; }
static uint64_t read64(const void *p) { uint64_t v; memcpy(&v,p,sizeof(v)); return v; }
static unsigned check_frames(const unsigned char *bytes, size_t size) {
 unsigned seen=0;
 for(size_t at=0; at+4<=size;) {
  uint32_t length=read32(bytes+at); if(!length) break;
  assert(length>=4 && length<=size-at-4);
  uint32_t cie=read32(bytes+at+4);
  if(cie) {
   assert(cie<=at+4 && length>=20);
   const unsigned char *c=bytes+at+4-cie;
   assert(c+17<=bytes+size && c[8]==1 && c[9]=='z' && c[10]=='R' && c[16]==0x10);
   const unsigned char *field=bytes+at+8;
   uintptr_t pc=(uintptr_t)field+read64(field); uint64_t range=read64(field+8);
   if(pc==outer_address && range==20) seen|=1;
   if(pc==inner_address && range==32) seen|=2;
  }
  at+=length+4;
 }
 return seen;
}
static void check_image(void *function) {
 Dl_info info; assert(dladdr(function,&info));
 const struct mach_header_64 *h=info.dli_fbase; assert(h->magic==MH_MAGIC_64);
 const char *cmd=(const char *)(h+1); int found=0; unsigned frames=0;
 for(unsigned i=0;i<h->ncmds;++i) {
  const struct load_command *lc=(const void *)cmd;
  if(lc->cmd==LC_SEGMENT_64) {
   const struct segment_command_64 *seg=(const void *)cmd;
   const struct section_64 *s=(const void *)(seg+1);
   assert(strcmp(seg->segname,"__LD"));
   for(unsigned j=0;j<seg->nsects;++j) if(!strcmp(s[j].sectname,"__unwind_info")) {
    assert(!strcmp(s[j].segname,"__TEXT") && s[j].size>=28); ++found;
   }
   if(!strcmp(seg->segname,"__TEXT")) for(unsigned j=0;j<seg->nsects;++j) if(!strcmp(s[j].sectname,"__eh_frame")) {
    const void *section=(const void *)((uintptr_t)h+s[j].addr-seg->vmaddr);
    frames|=check_frames(section,s[j].size);
   }
  }
  cmd+=lc->cmdsize;
 }
 assert(found==1);
 const char *dwarf=getenv("MEH_TEST_DWARF"); if(dwarf && strcmp(dwarf,"body")) assert(frames==3);
}
#ifdef STATIC
extern int outer(void (*)(void));
extern void inner(void);
#endif
int main(int argc, char **argv) {
 int (*call)(void (*)(void)); void *handle=NULL;
#ifdef STATIC
 (void)argc; (void)argv; call=outer; outer_address=(uintptr_t)outer; inner_address=(uintptr_t)inner;
#else
 assert(argc==2); handle=dlopen(argv[1],RTLD_NOW|RTLD_LOCAL); assert(handle);
 call=(void *)dlsym(handle,"outer"); outer_address=(uintptr_t)call; inner_address=(uintptr_t)dlsym(handle,"inner");
#endif
 assert(call && inner_address); check_image((void *)call);
 assert(call(capture)==42 && visited==3);
 if(handle) assert(!dlclose(handle)); return 0;
}
EOF
sdk=$(/usr/bin/xcrun --sdk macosx --show-sdk-path)
/usr/bin/clang --target=arm64-apple-macos15 -c "$tmp/body.s" -o "$tmp/body.o"
cat > "$tmp/dwarf-body.s" <<'EOF'
.text
.globl _discarded
.private_extern _discarded
_discarded:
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
EOF
awk '{ print }
 $0 == " stp x29, x30, [sp, #-16]!" { print ".cfi_def_cfa_offset 16\n.cfi_offset w29, -16\n.cfi_offset w30, -8" }
 $0 == " stp x20, x19, [sp, #-32]!" { print ".cfi_def_cfa_offset 32" }
 $0 == " stp x29, x30, [sp, #16]" { print ".cfi_offset w29, -16\n.cfi_offset w30, -8\n.cfi_offset w19, -24\n.cfi_offset w20, -32" }
' "$tmp/body.s" >> "$tmp/dwarf-body.s"
/usr/bin/clang --target=arm64-apple-macos15 -c "$tmp/dwarf-body.s" -o "$tmp/dwarf-body.o"
MEH_BACKEND= MEH_CACHE_DIR="$tmp/cache" "$compiler" build "$source_macho_eh_fixture" --stdlib "$root/stdlib" --runtime full --static-runtime --static-stdlib --strip always -o "$tmp/eh-fixture" > "$tmp/fixture-build.log" 2>&1 || { cat "$tmp/fixture-build.log" >&2; exit 1; }
MEH_EH_FIXTURE_DIR="$tmp" "$tmp/eh-fixture"
/usr/bin/clang --target=arm64-apple-macos15 -c "$tmp/manual.s" -o "$tmp/manual.o"
/usr/bin/clang --target=arm64-apple-macos15 -c "$tmp/manual-info.s" -o "$tmp/manual-info.o"
/usr/bin/clang --target=arm64-apple-macos15 -O2 -Wall -Wextra -Werror "$tmp/probe.c" -o "$tmp/probe"
/usr/bin/clang --target=arm64-apple-macos15 -O2 -DSTATIC -c "$tmp/probe.c" -o "$tmp/main.o"
# A discarded function's undefined reference must not become a root just
# because its unwind record points at it.
sed 's/^_dead:/_dead:\n bl _unreachable_missing/' "$tmp/body.s" > "$tmp/dead.s"
/usr/bin/clang --target=arm64-apple-macos15 -c "$tmp/dead.s" -o "$tmp/dead.o"
for variant in first second strong; do
 case "$variant" in first) value=11 ;; second) value=22 ;; strong) value=33 ;; esac
 {
  printf '.text\n.globl _weak\n'
  [ "$variant" = strong ] || printf '.weak_definition _weak\n'
  printf '_weak:\n mov w0, #%s\n ret\n' "$value"
  [ "$variant" != second ] || printf ' nop\n'
  printf 'Lend:\n.section __LD,__compact_unwind,regular,debug\n.p2align 3\n.quad _weak\n.long Lend-_weak,0x02000000\n.quad 0,0\n.subsections_via_symbols\n'
 } > "$tmp/$variant.s"
 /usr/bin/clang --target=arm64-apple-macos15 -c "$tmp/$variant.s" -o "$tmp/$variant.o"
 {
  printf '.text\n.globl _weak\n'
  [ "$variant" = strong ] || printf '.weak_definition _weak\n'
  printf '_weak:\n.cfi_startproc\n stp x29, x30, [sp, #-16]!\n.cfi_def_cfa_offset 16\n.cfi_offset w29, -16\n.cfi_offset w30, -8\n mov x29, sp\n.cfi_def_cfa w29, 16\n mov w0, #%s\n ldp x29, x30, [sp], #16\n ret\n' "$value"
  [ "$variant" != second ] || printf ' nop\n'
  printf '.cfi_endproc\n.subsections_via_symbols\n'
 } > "$tmp/dwarf-$variant.s"
 /usr/bin/clang --target=arm64-apple-macos15 -c "$tmp/dwarf-$variant.s" -o "$tmp/dwarf-$variant.o"
done
cat > "$tmp/weak-probe.c" <<'EOF'
#include <assert.h>
#include <dlfcn.h>
#include <stdlib.h>
int main(int argc, char **argv) {
 assert(argc==3); void *h=dlopen(argv[1],RTLD_NOW|RTLD_LOCAL); assert(h);
 int (*f)(void)=(void *)dlsym(h,"weak"); assert(f && f()==atoi(argv[2]));
 assert(!dlclose(h)); return 0;
}
EOF
/usr/bin/clang "$tmp/weak-probe.c" -o "$tmp/weak-probe"
cat > "$tmp/exception.m" <<'EOF'
#import <Foundation/Foundation.h>

int catch_exception(int raise)
{
 @try {
  if (raise) [NSException raise:@"UnwindFixture" format:@"fixture"];
  return 37;
 } @catch (NSException *exception) {
  return [exception.name isEqualToString:@"UnwindFixture"] ? 73 : 1;
 }
}
EOF
cat > "$tmp/exception-probe.c" <<'EOF'
extern int catch_exception(int);
int main(void)
{
 return catch_exception(0) == 37 && catch_exception(1) == 73 ? 0 : 1;
}
EOF
/usr/bin/clang --target=arm64-apple-macos15 -O2 -fobjc-exceptions -c "$tmp/exception.m" -o "$tmp/exception.o"
/usr/bin/clang --target=arm64-apple-macos15 -c "$tmp/exception-probe.c" -o "$tmp/exception-probe.o"
otool -l "$tmp/exception.o" > "$tmp/exception-sections"
grep -q 'sectname __compact_unwind' "$tmp/exception-sections"
! grep -q 'sectname __eh_frame' "$tmp/exception-sections"
for invalid in size dwarf personality encoding missing range duplicate crossing; do
 printf '.section __LD,__compact_unwind,regular,debug\n.p2align 3\n' > "$tmp/$invalid.s"
 case "$invalid" in
  size) printf '.byte 0\n' >> "$tmp/$invalid.s" ;;
  dwarf) printf '.quad _outer\n.long 20,0x03000000\n.quad 0,0\n' >> "$tmp/$invalid.s" ;;
  personality) printf '.quad _outer\n.long 20,0x44000000\n.quad 0,0\n' >> "$tmp/$invalid.s" ;;
  encoding) printf '.quad _outer\n.long 20,0x04000020\n.quad 0,0\n' >> "$tmp/$invalid.s" ;;
  missing) printf '.quad 0\n.long 20,0x04000000\n.quad 0,0\n' >> "$tmp/$invalid.s" ;;
  range) printf '.quad _outer\n.long 0,0x04000000\n.quad 0,0\n' >> "$tmp/$invalid.s" ;;
  duplicate) printf '.quad _outer\n.long 20,0x04000000\n.quad 0,0\n' >> "$tmp/$invalid.s" ;;
  crossing) printf '.quad _outer\n.long 24,0x04000000\n.quad 0,0\n' >> "$tmp/$invalid.s" ;;
 esac
 /usr/bin/clang --target=arm64-apple-macos15 -c "$tmp/$invalid.s" -o "$tmp/$invalid.o"
done
for backend in '' llvm; do
 MEH_BACKEND="$backend" MEH_CACHE_DIR="$tmp/cache" "$compiler" build "$root/tools/mld/main.meh" --stdlib "$root/stdlib" --runtime full --static-runtime --static-stdlib --strip always --force -o "$tmp/mld" > "$tmp/build.log" 2>&1 || { cat "$tmp/build.log" >&2; exit 1; }
 for mode in full live; do
  live_arg=
  [ "$mode" != live ] || live_arg=-dead_strip
  for linker in apple meh; do
   tool=/usr/bin/ld; [ "$linker" != meh ] || tool="$tmp/mld"
   "$tool" -arch arm64 -platform_version macos 15.0 15.0 -syslibroot "$sdk" -lSystem -lobjc \
    -framework Foundation $live_arg "$tmp/exception.o" "$tmp/exception-probe.o" -o "$tmp/exception-probe"
   /usr/bin/codesign -s - -f "$tmp/exception-probe"
   /usr/bin/dyld_info -validate_only "$tmp/exception-probe"
   "$tmp/exception-probe"
   for flavour in body dwarf-body unrelocated fde-only; do
   "$tool" -arch arm64 -platform_version macos 15.0 15.0 -syslibroot "$sdk" -lSystem $live_arg -dylib "$tmp/$flavour.o" "$tmp/manual.o" "$tmp/manual-info.o" -o "$tmp/body.dylib"
   /usr/bin/codesign -s - -f "$tmp/body.dylib"
   /usr/bin/dyld_info -validate_only "$tmp/body.dylib"
   MEH_TEST_DWARF="$flavour" "$tmp/probe" "$tmp/body.dylib"
   "$tool" -arch arm64 -platform_version macos 15.0 15.0 -syslibroot "$sdk" -lSystem $live_arg "$tmp/$flavour.o" "$tmp/manual.o" "$tmp/manual-info.o" "$tmp/main.o" -o "$tmp/program"
   /usr/bin/codesign -s - -f "$tmp/program"
   /usr/bin/dyld_info -validate_only "$tmp/program"
   MEH_TEST_DWARF="$flavour" "$tmp/program"
   done
   if [ "$mode" = live ]; then
    "$tool" -arch arm64 -platform_version macos 15.0 15.0 -syslibroot "$sdk" -lSystem -dead_strip -dylib "$tmp/dead.o" -o "$tmp/dead.dylib"
    /usr/bin/codesign -s - -f "$tmp/dead.dylib"
    "$tmp/probe" "$tmp/dead.dylib"
   fi
   for weak_style in '' dwarf-; do
   for selection in first second strong; do
    case "$selection" in
     first) inputs="$tmp/${weak_style}first.o $tmp/${weak_style}second.o"; expected=11 ;;
     second) inputs="$tmp/${weak_style}second.o $tmp/${weak_style}first.o"; expected=22 ;;
     strong) inputs="$tmp/${weak_style}first.o $tmp/${weak_style}second.o $tmp/${weak_style}strong.o"; expected=33 ;;
    esac
    "$tool" -arch arm64 -platform_version macos 15.0 15.0 -syslibroot "$sdk" -lSystem $live_arg -dylib $inputs -o "$tmp/weak.dylib"
    /usr/bin/codesign -s - -f "$tmp/weak.dylib"
    "$tmp/weak-probe" "$tmp/weak.dylib" "$expected"
   done
   done
   printf 'compact unwind: %s %s %s passed\n' "${backend:-direct}" "$mode" "$linker"
  done
 done
 for invalid in size dwarf personality encoding missing range duplicate crossing; do
  if "$tmp/mld" -arch arm64 -platform_version macos 15.0 15.0 -syslibroot "$sdk" -lSystem -dylib "$tmp/body.o" "$tmp/$invalid.o" -o "$tmp/invalid.dylib" > "$tmp/error" 2>&1; then
   printf 'accepted invalid compact unwind: %s\n' "$invalid" >&2; exit 1
  fi
  case "$invalid" in
   size) expected='invalid compact unwind record array' ;;
   dwarf) expected='missing DWARF frame for compact unwind range' ;;
   personality) expected='invalid compact unwind personality relocation' ;;
   encoding) expected='invalid ARM64 compact unwind encoding' ;;
   missing) expected='missing compact unwind function relocation' ;;
   range) expected='invalid compact unwind function range' ;;
   duplicate) expected='duplicate unwind instruction range' ;;
   crossing) expected='compact unwind range crosses an atom boundary' ;;
  esac
  grep -q "$expected" "$tmp/error" || { cat "$tmp/error" >&2; exit 1; }
 done
done

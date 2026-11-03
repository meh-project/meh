#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: macho_weak_absolute_test.sh COMPILER}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
[ "$(uname -s):$(uname -m)" = Darwin:arm64 ] || exit 0
tmp=$(mktemp -d /tmp/meh-macho-weak-absolute.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Weak absolute artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
. "$root/tests/object/source_groups.sh"
source_macho_weak_absolute=$(object_test_source "$root/tests/object/macho_weak_absolute.meh" "$tmp/source-macho_weak_absolute")
cat > "$tmp/normal.s" <<'ASM'
.globl _answer
.weak_definition _answer
_answer = 42
.subsections_via_symbols
ASM
sed 's/weak_definition/weak_def_can_be_hidden/' "$tmp/normal.s" > "$tmp/auto.s"
sed '/weak_definition/a\
.private_extern _answer
' "$tmp/normal.s" > "$tmp/private.s"
sed '/subsections_via_symbols/d' "$tmp/normal.s" > "$tmp/unsplit.s"
sed 's/= 42/= 17/' "$tmp/normal.s" > "$tmp/other.s"
sed '/weak_definition/d' "$tmp/other.s" > "$tmp/strong.s"
cat > "$tmp/use.s" <<'ASM'
.text
.globl _get
_get:
 adrp x0, _answer@GOTPAGE
 ldr x0, [x0, _answer@GOTPAGEOFF]
 ret
.data
.p2align 3
.globl _pointer
_pointer: .quad _answer
.subsections_via_symbols
ASM
cat > "$tmp/section.s" <<'ASM'
.text
.globl _answer
.weak_definition _answer
_answer: ret
.subsections_via_symbols
ASM
for name in normal auto private unsplit other strong use section; do /usr/bin/clang -target arm64-apple-macos15 -c "$tmp/$name.s" -o "$tmp/$name.o"; done
cat > "$tmp/probe.c" <<'C'
#include <dlfcn.h>
#include <stdint.h>
#include <stdlib.h>
int main(int argc, char **argv) {
 if (argc != 3) return 1;
 void *h = dlopen(argv[1], RTLD_NOW | RTLD_LOCAL);
 if (!h) return 2;
 uintptr_t expected = atoi(argv[2]) ? 42 : 0;
 if ((uintptr_t)dlsym(h, "answer") != expected) return 3;
 uintptr_t *pointer = dlsym(h, "pointer");
 uintptr_t (*get)(void) = (uintptr_t (*)(void))dlsym(h, "get");
 if (!pointer || *pointer != 42 || !get || get() != 42) return 4;
 return dlclose(h) != 0;
}
C
/usr/bin/clang "$tmp/probe.c" -o "$tmp/probe"
export MEH_CACHE_DIR="$tmp/cache"
MEH_BACKEND= "$compiler" build "$root/tools/mld/main.meh" --stdlib "$root/stdlib" --static-runtime --static-stdlib -o "$tmp/mld"
MEH_BACKEND= "$compiler" build "$source_macho_weak_absolute" --stdlib "$root/stdlib" --runtime full --static-runtime --static-stdlib -o "$tmp/check"
sdk=$(/usr/bin/xcrun --sdk macosx --show-sdk-path)
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/expected-leaks"
for kind in normal auto private unsplit; do
 MEH_LEAK=1 "$tmp/check" "$tmp/$kind.o" "$tmp/use.o" "$tmp/$kind.api" 2> "$tmp/leaks"
 cmp "$tmp/expected-leaks" "$tmp/leaks"
 for mode in full live; do
  set --; [ "$mode" != live ] || set -- -dead_strip
  for linker in apple mld; do
   tool=/usr/bin/ld; [ "$linker" != mld ] || tool="$tmp/mld"
   "$tool" -arch arm64 -platform_version macos 15 15 -syslibroot "$sdk" -lSystem -dylib "$@" -o "$tmp/$kind.$linker.$mode.dylib" "$tmp/$kind.o" "$tmp/use.o"
  done
 done
 for image in "$tmp/$kind."*.dylib; do
  /usr/bin/codesign --force --sign - "$image" > "$tmp/signing" 2>&1
  /usr/bin/xcrun dyld_info -exports "$image" > "$tmp/exports"
  /usr/bin/otool -hv "$image" > "$tmp/header"
  if grep -Eq 'WEAK_DEFINES|BINDS_TO_WEAK' "$tmp/header"; then echo 'weak absolute image flags' >&2; exit 1; fi
  if grep -q '\[weak-def\]' "$tmp/exports"; then echo 'weak absolute export' >&2; exit 1; fi
  visible=1; [ "$kind" != private ] || visible=0
  if [ "$visible" = 1 ]; then grep -q '0x0000002A.*_answer.*\[absolute\]' "$tmp/exports"; fi
  "$tmp/probe" "$image" "$visible"
  if /usr/bin/otool -l "$image" | grep -q LC_SYMTAB; then
   /usr/bin/nm -m "$image" > "$tmp/symbols"
   if grep -E '_answer$' "$tmp/symbols" | grep -q 'weak'; then echo 'weak absolute nlist flag' >&2; exit 1; fi
  fi
 done
done
for other in other strong; do
 for linker in apple mld; do
  tool=/usr/bin/ld; [ "$linker" != mld ] || tool="$tmp/mld"
  if "$tool" -arch arm64 -platform_version macos 15 15 -syslibroot "$sdk" -lSystem -dylib -o "$tmp/duplicate.dylib" "$tmp/normal.o" "$tmp/$other.o" > "$tmp/error" 2>&1; then echo 'coalesced duplicate absolute definitions' >&2; exit 1; fi
  grep -q 'duplicate' "$tmp/error"
 done
done
for reverse in 0 1; do
 set -- "$tmp/normal.o" "$tmp/section.o"; [ "$reverse" = 0 ] || set -- "$tmp/section.o" "$tmp/normal.o"
 for linker in apple mld; do
  tool=/usr/bin/ld; [ "$linker" != mld ] || tool="$tmp/mld"
  "$tool" -arch arm64 -platform_version macos 15 15 -syslibroot "$sdk" -lSystem -dylib -o "$tmp/selected.$linker.$reverse.dylib" "$@" "$tmp/use.o"
  "$tmp/probe" "$tmp/selected.$linker.$reverse.dylib" 1
 done
done
/usr/bin/ld -arch arm64 -platform_version macos 15 15 -syslibroot "$sdk" -lSystem -dylib -install_name @rpath/provider.dylib -o "$tmp/provider.dylib" "$tmp/section.o"
for kind in normal auto private; do
 for linker in apple mld; do
  tool=/usr/bin/ld; set -- -no_fixup_chains
  if [ "$linker" = mld ]; then tool="$tmp/mld"; set --; fi
  image="$tmp/override.$kind.$linker.dylib"
  "$tool" -arch arm64 -platform_version macos 15 15 -syslibroot "$sdk" -lSystem -dylib -rpath @loader_path "$@" -o "$image" "$tmp/$kind.o" "$tmp/use.o" "$tmp/provider.dylib"
  /usr/bin/objdump --macho --weak-bind "$image" > "$tmp/overrides"
  grep -Eq 'strong[[:space:]]+_answer$' "$tmp/overrides"
  /usr/bin/otool -hv "$image" > "$tmp/header"
  if [ "$kind" = private ]; then
   if grep -q WEAK_DEFINES "$tmp/header"; then echo 'private override has public weak-definition flag' >&2; exit 1; fi
  else grep -q WEAK_DEFINES "$tmp/header"; fi
 done
done
printf 'Weak-marked absolutes: strong selection, visibility, duplicates, pointers/GOT and API/CLI full/live output match Apple ld\n'

#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: macho_weak_absolute_test.sh COMPILER}
mld=${2:-}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
[ "$(uname -s):$(uname -m)" = Darwin:arm64 ] || exit 0
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-macho-weak-absolute.XXXXXX")
cleanup() {
 status=$?
 if [ "$status" = 0 ]; then rm -rf "$tmp"; return; fi
 printf 'Weak absolute failed: case=%s strip=%s linker=%s fixups=%s linked providers=%s load order=%s SDK=%s\n' \
  "${kind:-setup}" "${mode:-setup}" "${control:-apple}" "${fixups:-legacy}" "${providers:-none}" "${order:-link}" "$(xcrun --sdk macosx --show-sdk-version)" >&2
 /usr/bin/ld -v >&2
 printf 'Weak absolute artefacts: %s\n' "$tmp" >&2
}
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
 if (argc != 3 && argc != 5) return 1;
 if (argc == 5 && argv[4][0] == 'b' && !dlopen(argv[3], RTLD_NOW | RTLD_GLOBAL)) return 5;
 void *h = dlopen(argv[1], RTLD_NOW | RTLD_LOCAL | RTLD_FIRST);
 if (!h) return 2;
 if (argc == 5 && argv[4][0] == 'a' && !dlopen(argv[3], RTLD_NOW | RTLD_GLOBAL)) return 5;
 uintptr_t expected = atoi(argv[2]) ? 42 : 0;
 if ((uintptr_t)dlsym(h, "answer") != expected) return 3;
 uintptr_t *pointer = dlsym(h, "pointer");
 uintptr_t (*get)(void) = (uintptr_t (*)(void))dlsym(h, "get");
 if (!pointer || *pointer != 42 || !get || get() != 42) return 4;
 return dlclose(h) != 0;
}
C
/usr/bin/clang "$tmp/probe.c" -o "$tmp/probe"
sdk=$(/usr/bin/xcrun --sdk macosx --show-sdk-path)
link_image() {
 "$tool" -arch arm64 -platform_version macos 15 15 -syslibroot "$sdk" -lSystem -dylib "$@"
}
check_absolute() {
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
}
check_override() {
 /usr/bin/objdump --macho --weak-bind "$image" > "$tmp/overrides"
 marker=0
 if grep -Eq 'strong[[:space:]]+_answer$' "$tmp/overrides"; then marker=1; fi
 if [ "$marker" = 0 ]; then
  case "$control:$kind" in
   apple:auto|apple:private) printf 'Apple legacy weak marker absent for %s (%s)\n' "$kind" "$mode" ;;
   *) echo 'missing strong absolute override marker' >&2; exit 1 ;;
  esac
 fi
 /usr/bin/otool -hv "$image" > "$tmp/header"
 visible=1
 if [ "$kind" = private ]; then
  visible=0
  if grep -q WEAK_DEFINES "$tmp/header"; then echo 'private override has public weak-definition flag' >&2; exit 1; fi
 elif [ "$marker" = 1 ]; then grep -q WEAK_DEFINES "$tmp/header"
 else ! grep -q WEAK_DEFINES "$tmp/header"; fi
 for order in before after; do "$tmp/probe" "$image" "$visible" "$tmp/provider.dylib" "$order"; done
}
check_linker() {
 control=$1; tool=$2; order=link; providers=none
 for kind in normal auto private unsplit; do
  for mode in full live; do
   set --; [ "$control" != apple ] || set -- -no_fixup_chains
   if [ "$mode" = live ]; then set -- "$@" -dead_strip; fi
   image="$tmp/$kind.$control.$mode.dylib"
   link_image "$@" -o "$image" "$tmp/$kind.o" "$tmp/use.o"
   check_absolute
  done
 done
 mode=full
 for kind in other strong; do
  if link_image -o "$tmp/duplicate.dylib" "$tmp/normal.o" "$tmp/$kind.o" > "$tmp/error" 2>&1; then echo 'coalesced duplicate absolute definitions' >&2; exit 1; fi
  grep -q 'duplicate' "$tmp/error"
 done
 kind=selection
 for order in absolute-first weak-first; do
  set -- "$tmp/normal.o" "$tmp/section.o"
  if [ "$order" = weak-first ]; then set -- "$tmp/section.o" "$tmp/normal.o"; fi
  link_image -o "$tmp/selected.$control.dylib" "$@" "$tmp/use.o"
  "$tmp/probe" "$tmp/selected.$control.dylib" 1
 done
 providers=provider
 for kind in normal auto private; do
  for mode in full live; do
   order=link
   set --; [ "$control" != apple ] || set -- -no_fixup_chains
   if [ "$mode" = live ]; then set -- "$@" -dead_strip; fi
   image="$tmp/override.$kind.$control.$mode.dylib"
   link_image -rpath @loader_path "$@" -o "$image" "$tmp/$kind.o" "$tmp/use.o" "$tmp/provider.dylib"
   check_override
  done
 done
}
tool=/usr/bin/ld
link_image -no_fixup_chains -install_name @rpath/provider.dylib -o "$tmp/provider.dylib" "$tmp/section.o"
check_linker apple /usr/bin/ld
# Apple can encode the auto override differently with chained fixups. Exercise
# both provider load orders against the same runtime expectations.
control=apple; tool=/usr/bin/ld; kind=auto; fixups=default
for mode in full live; do
 order=link
 set --; [ "$mode" != live ] || set -- -dead_strip
 image="$tmp/override.auto.apple.$mode.default.dylib"
 link_image -rpath @loader_path "$@" -o "$image" "$tmp/auto.o" "$tmp/use.o" "$tmp/provider.dylib"
 /usr/bin/objdump --macho --weak-bind "$image" > "$image.weak-bind"
 for order in before after; do "$tmp/probe" "$image" 1 "$tmp/provider.dylib" "$order"; done
done

export MEH_CACHE_DIR="$tmp/cache"
control=api; fixups=legacy; kind=setup; mode=setup; order=link; providers=none
if [ -z "$mld" ]; then
 mld="$tmp/mld"
 "$compiler" build "$root/tools/mld" --stdlib "$root/stdlib" --static-runtime --static-stdlib -o "$mld"
fi
"$compiler" build "$source_macho_weak_absolute" --stdlib "$root/stdlib" --runtime full --static-runtime --static-stdlib -o "$tmp/check"
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/expected-leaks"
for kind in normal auto private unsplit; do
 MEH_LEAK=1 "$tmp/check" "$tmp/$kind.o" "$tmp/use.o" "$tmp/$kind.api" 2> "$tmp/leaks"
 cmp "$tmp/expected-leaks" "$tmp/leaks"
 for mode in plain symbols live; do image="$tmp/$kind.api.$mode.dylib"; check_absolute; done
done
providers=provider
for kind in normal auto private; do
 MEH_LEAK=1 "$tmp/check" "$tmp/$kind.o" "$tmp/use.o" "$tmp/override.$kind.api" "$tmp/provider.dylib" 2> "$tmp/leaks"
 cmp "$tmp/expected-leaks" "$tmp/leaks"
 for mode in plain symbols live; do
  order=link
  image="$tmp/override.$kind.api.$mode.dylib"
  /usr/bin/codesign --force --sign - "$image" > "$tmp/signing" 2>&1
  check_override
 done
done
check_linker mld "$mld"
printf 'Weak-marked absolutes passed Apple and Meh API/CLI checks in full and dead-stripped links\n'

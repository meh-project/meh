#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: macho_signing_test.sh COMPILER}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
[ "$(uname -s):$(uname -m)" = Darwin:arm64 ] || exit 0
tmp=$(mktemp -d /tmp/meh-macho-signing.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Mach-O signing artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
. "$root/tests/object/source_groups.sh"
source_macho_signing=$(object_test_source "$root/tests/object/macho_signing.meh" "$tmp/source-macho_signing")
cat > "$tmp/body.s" <<'ASM'
.text
.p2align 2
.globl _main, _answer
_main: mov w0, #0
 ret
_answer: mov w0, #42
 ret
.data
.p2align 3
.globl _pointers
_pointers:
.rept 2050
 .quad _answer
.endr
.subsections_via_symbols
ASM
cat > "$tmp/load.c" <<'C'
#include <assert.h>
#include <dlfcn.h>
int main(int argc, char **argv) {
 assert(argc==2); void *library=dlopen(argv[1],RTLD_NOW|RTLD_LOCAL); assert(library);
 int (*answer)(void)=(void *)dlsym(library,"answer"); void **pointers=dlsym(library,"pointers");
 assert(answer && pointers && answer()==42);
 for(unsigned i=0;i<2050;++i) assert(pointers[i]==(void *)answer);
 assert(!dlclose(library)); return 0;
}
C
/usr/bin/clang -Wall -Wextra -Werror "$tmp/load.c" -o "$tmp/load"
/usr/bin/clang -target arm64-apple-macos15 -c "$tmp/body.s" -o "$tmp/body.o"
sdk=$(/usr/bin/xcrun --sdk macosx --show-sdk-path)
mkdir "$tmp/out with spaces"
export MEH_CACHE_DIR="$tmp/cache"
for backend in '' llvm; do
 MEH_BACKEND="$backend" "$compiler" test "$source_macho_signing" --stdlib "$root/stdlib" --runtime full --static-runtime --static-stdlib --workers 1 --timeout 30
 MEH_BACKEND="$backend" "$compiler" build "$root/tools/mld/main.meh" --stdlib "$root/stdlib" --runtime full --static-runtime --static-stdlib -o "$tmp/mld" --force
 MEH_BACKEND="$backend" "$compiler" build "$root/tools/mob/main.meh" --stdlib "$root/stdlib" --runtime full --static-runtime --static-stdlib -o "$tmp/mob" --force
 for kind in executable dylib; do
  for policy in default yes no yes-no no-yes operand; do
   set --
   case "$policy" in
    yes) set -- -adhoc_codesign ;;
    no) set -- -no_adhoc_codesign ;;
    yes-no) set -- -adhoc_codesign -no_adhoc_codesign ;;
    no-yes) set -- -no_adhoc_codesign -adhoc_codesign ;;
    operand) set -- -no_adhoc_codesign -rpath -adhoc_codesign ;;
   esac
   if [ "$kind" = dylib ]; then set -- "$@" -dylib -install_name @rpath/signing.dylib; fi
   for linker in apple mld; do
    tool=/usr/bin/ld; if [ "$linker" = mld ]; then tool="$tmp/mld"; fi
    output="$tmp/out with spaces/$linker-$kind-$policy"
    "$tool" -arch arm64 -platform_version macos 15 15 -syslibroot "$sdk" -lSystem "$tmp/body.o" "$@" -o "$output"
    "$tmp/mob" "$output" > "$tmp/inspection"
    case "$policy" in
     no|yes-no|operand)
      if /usr/bin/codesign -d "$output" > "$tmp/signature" 2>&1; then echo 'unsigned request produced a signature' >&2; exit 1; fi
      if grep -q '^code-signature:' "$tmp/inspection"; then echo 'mob found a signature in unsigned output' >&2; exit 1; fi ;;
     *)
      /usr/bin/codesign --verify --strict "$output"
      /usr/bin/codesign -d --verbose=4 "$output" > "$tmp/signature" 2>&1
      grep -q '^Signature=adhoc$' "$tmp/signature"
      ruby "$root/tests/object/macho_image_reader/check_signatures.rb" "$output" "$tmp/signature" "$tmp/inspection"
      if [ "$kind" = dylib ]; then "$tmp/load" "$output"; else "$output"; fi ;;
    esac
    if [ "$linker" = mld ] && [ "$policy" = default ]; then
     cp "$output" "$tmp/first"
     "$tool" -arch arm64 -platform_version macos 15 15 -syslibroot "$sdk" -lSystem "$tmp/body.o" "$@" -o "$output"
     cmp "$tmp/first" "$output"
    fi
   done
  done
 done
 # Both policies must work with the external signer denied. Verification is
 # performed outside the sandbox with Apple's independent signing utility.
 profile='(version 1)(allow default)(deny process-exec (literal "/usr/bin/codesign"))'
 output="$tmp/out with spaces/denied"
 /usr/bin/sandbox-exec -p "$profile" "$tmp/mld" -arch arm64 -platform_version macos 15 15 -syslibroot "$sdk" -lSystem "$tmp/body.o" -o "$output"
 /usr/bin/codesign --verify --strict "$output"
 MEH_BACKEND="$backend" "$compiler" build "$root/tests/object/macho_adhoc_api/main.meh" --stdlib "$root/stdlib" --runtime full --static-runtime --static-stdlib -o "$tmp/api" --force
 "$tmp/mld" -arch arm64 -platform_version macos 15 15 -syslibroot "$sdk" -lSystem "$tmp/body.o" -no_adhoc_codesign -o "$tmp/unsigned"
 if ! MEH_LEAK=1 "$tmp/api" "$tmp/unsigned" "$tmp/replaced" > "$tmp/api.out" 2> "$tmp/api.err"; then
  cat "$tmp/api.out" "$tmp/api.err" >&2; exit 1
 fi
 grep -q '^meh leak report: 0 object(s) never freed' "$tmp/api.err"
 /usr/bin/codesign --verify --strict "$tmp/replaced"
 /usr/bin/sandbox-exec -p "$profile" "$tmp/mld" -arch arm64 -platform_version macos 15 15 -syslibroot "$sdk" -lSystem "$tmp/body.o" -no_adhoc_codesign -o "$output"
 if /usr/bin/codesign -d "$output" > "$tmp/signature" 2>&1; then echo 'unsigned request used signing' >&2; exit 1; fi
done
printf 'Mach-O signing: Apple policy parity, ordered overrides, executable/dylib loading, deterministic output and independently hashed mob inspection pass on both backends\n'

#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: macho_strip_test.sh COMPILER}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
[ "$(uname -s):$(uname -m)" = Darwin:arm64 ] || exit 0
tmp=$(mktemp -d /tmp/meh-macho-strip.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Mach-O stripping artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
cat > "$tmp/body.s" <<'ASM'
.text
.p2align 2
.globl _main, _answer
_main: mov w0, #0
 ret
_answer: mov w0, #42
 ret
private_name_to_remove_from_stripped_image: ret
.data
.p2align 3
.globl _pointers
_pointers:
.rept 20000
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
 for(unsigned i=0;i<20000;++i) assert(pointers[i]==(void *)answer);
 assert(!dlclose(library)); return 0;
}
C
/usr/bin/clang -Wall -Wextra -Werror "$tmp/load.c" -o "$tmp/load"
/usr/bin/clang -target arm64-apple-macos15 -c "$tmp/body.s" -o "$tmp/body.o"
# Keep allocation tracking small; the separate load test stresses long fixups.
sed 's/20000/16/' "$tmp/body.s" > "$tmp/small.s"
/usr/bin/clang -target arm64-apple-macos15 -c "$tmp/small.s" -o "$tmp/small.o"
sdk=$(/usr/bin/xcrun --sdk macosx --show-sdk-path)
export MEH_CACHE_DIR="$tmp/cache"
for backend in '' llvm; do
 MEH_BACKEND="$backend" "$compiler" build "$root/tests/object/macho_strip_api/main.meh" --stdlib "$root/stdlib" --runtime full --static-runtime --static-stdlib -o "$tmp/api"
 "$tmp/api" "$tmp/body.o" "$sdk" "$tmp/image" > "$tmp/api.log" 2>&1 || { cat "$tmp/api.log"; exit 1; }
 cat "$tmp/api.log"
 MEH_LEAK=1 "$tmp/api" "$tmp/small.o" "$sdk" "$tmp/small" > "$tmp/leaks" 2>&1 || { cat "$tmp/leaks"; exit 1; }
 grep -q '^meh leak report: 0 object(s) never freed' "$tmp/leaks"
 for kind in executable dylib; do
  image="$tmp/image-$kind"
  /usr/bin/codesign --verify --strict "$image"
  /usr/bin/dyld_info -validate_only "$image"
  /usr/bin/otool -l "$image" > "$tmp/commands"
  if grep -Eq 'cmd LC_(SYMTAB|DYSYMTAB)$' "$tmp/commands"; then echo 'symbol command retained' >&2; exit 1; fi
  if LC_ALL=C grep -aq 'private_name_to_remove_from_stripped_image' "$image"; then echo 'stripped name retained' >&2; exit 1; fi
  if [ "$kind" = executable ]; then "$image"; else "$tmp/load" "$image"; fi
 done
done
printf 'Internal Mach-O stripping passed with both compiler backends\n'

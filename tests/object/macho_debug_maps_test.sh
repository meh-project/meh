#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: macho_debug_maps_test.sh COMPILER}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
[ "$(uname -s):$(uname -m)" = Darwin:arm64 ] || exit 0
tmp=$(mktemp -d /tmp/meh-debug-maps.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Debug map artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
. "$root/tests/object/source_groups.sh"
source_macho_debug_maps=$(object_test_source "$root/tests/object/macho_debug_maps.meh" "$tmp/source-macho_debug_maps")
mkdir "$tmp/objects with spaces"
cat > "$tmp/main.c" <<'C'
extern int helper(int);
int main(void) { return helper(1) - 8; }
C
cat > "$tmp/helper.c" <<'C'
static int hidden = 3;
int visible = 4;
int helper(int x) { return x + hidden + visible; }
int unusedFunction(void) { return 91; }
int unusedGlobal = 92;
C
cat > "$tmp/unselected.c" <<'C'
int unselectedFunction(void) { return 93; }
C
cat > "$tmp/load.c" <<'C'
#include <assert.h>
#include <dlfcn.h>
int main(int argc, char **argv) {
 assert(argc==2); void *library=dlopen(argv[1], RTLD_NOW|RTLD_LOCAL); assert(library);
 int (*helper)(int)=(void *)dlsym(library,"helper"); assert(helper && helper(1)==8);
 assert(!dlclose(library)); return 0;
}
C
/usr/bin/clang -Wall -Wextra -Werror "$tmp/load.c" -o "$tmp/load"
for source in main helper unselected; do
 /usr/bin/clang -target arm64-apple-macos15 -gdwarf-4 -O0 -c "$tmp/$source.c" -o "$tmp/objects with spaces/$source.o"
done
/usr/bin/ar rcs "$tmp/objects with spaces/helper.a" "$tmp/objects with spaces/helper.o" "$tmp/objects with spaces/unselected.o"
sdk=$(/usr/bin/xcrun --sdk macosx --show-sdk-path)
export MEH_CACHE_DIR="$tmp/cache"
for backend in '' llvm; do
 MEH_BACKEND="$backend" "$compiler" test "$source_macho_debug_maps" --stdlib "$root/stdlib" --runtime full --static-runtime --static-stdlib --workers 1 --timeout 30
 MEH_BACKEND="$backend" "$compiler" build "$root/tools/mld/main.meh" --stdlib "$root/stdlib" --runtime full --static-runtime --static-stdlib -o "$tmp/mld" --force
 MEH_BACKEND="$backend" "$compiler" build "$root/tools/mob/main.meh" --stdlib "$root/stdlib" --runtime full --static-runtime --static-stdlib -o "$tmp/mob" --force
 for storage in object archive; do
  input="$tmp/objects with spaces/helper.o"
  if [ "$storage" = archive ]; then input="$tmp/objects with spaces/helper.a"; fi
  for mode in executable dead dead-x dylib; do
   set -- -arch arm64 -platform_version macos 15.0 15.0 -syslibroot "$sdk" -lSystem
   case "$mode" in dead) set -- "$@" -dead_strip ;; dead-x) set -- "$@" -dead_strip -x ;; dylib) set -- "$@" -dylib -install_name @rpath/probe.dylib ;; esac
   for linker in apple mld; do
    tool=/usr/bin/ld; if [ "$linker" = mld ]; then tool="$tmp/mld"; fi
    output="$tmp/$linker-$storage-$mode"
    # Relative operands must still leave absolute, usable object references.
    (cd "$tmp"; "$tool" "$@" 'objects with spaces/main.o' "objects with spaces/${input##*/}" -o "$output")
    /usr/bin/dsymutil --dump-debug-map "$output" > "$output.map" 2> "$output.map-errors"
    test ! -s "$output.map-errors" || { cat "$output.map-errors" >&2; exit 1; }
    /usr/bin/dsymutil "$output" -o "$output.dSYM" > "$output.dsym-log" 2>&1
    test ! -s "$output.dsym-log" || { cat "$output.dsym-log" >&2; exit 1; }
    /usr/bin/dwarfdump --verify "$output.dSYM" > "$output.verify" 2>&1
    /usr/bin/nm -ap "$output" > "$output.nm"
    /usr/bin/codesign --force --sign - "$output"
    "$tmp/mob" "$output" > "$output.inspect"
    if [ "$mode" = dylib ]; then "$tmp/load" "$output"; else "$output"; fi
   done
   ruby "$root/tests/object/macho_debug_maps/compare.rb" "$tmp/apple-$storage-$mode" "$tmp/mld-$storage-$mode" "$mode"
   while read -r address source; do
    /usr/bin/dwarfdump --lookup "$address" "$tmp/mld-$storage-$mode.dSYM" > "$tmp/lookup"
    grep -Fq "$source" "$tmp/lookup" || { cat "$tmp/lookup" >&2; exit 1; }
   done < "$tmp/mld-$storage-$mode.lookups"
  done
 done
 ruby "$root/tests/object/macho_debug_maps/malformed.rb" "$tmp/mld-object-executable" "$tmp"
 for damaged in "$tmp"/bad-debug-*.image; do
  if "$tmp/mob" "$damaged" > "$tmp/rejected.out" 2> "$tmp/rejected.err"; then echo "accepted $damaged" >&2; exit 1; fi
  test ! -s "$tmp/rejected.out"
  grep -Fq 'debug-map' "$tmp/rejected.err" || { cat "$tmp/rejected.err" >&2; exit 1; }
 done
done
printf 'Mach-O debug maps: API/mob inspection, Apple parity, source lookup, dead stripping, local symbols, archives, paths with spaces and malformed records pass on both backends\n'

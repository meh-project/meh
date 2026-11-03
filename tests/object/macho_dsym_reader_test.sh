#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: macho_dsym_reader_test.sh COMPILER}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
[ "$(uname -s):$(uname -m)" = Darwin:arm64 ] || exit 0
tmp=$(mktemp -d "${TMPDIR:-/tmp}/meh-dsym-reader.XXXXXX")
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'dSYM reader artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
mkdir -p "$tmp/check-source"
cp "$root/tests/object/macho_dsym_reader.meh" "$tmp/check-source/main.meh"
mkdir -p "$tmp/unit-source"
cp "$root/tests/object/dwarf_info.meh" "$tmp/unit-source/main.meh"
cat > "$tmp/types header.h" <<'C'
struct Pair { int count; double scale; };
C
cat > "$tmp/main.c" <<'C'
#include "types header.h"
struct Pair value = { 7, 2.5 };
enum Choice { First = -1, Second = 7 };
union Payload { long number; char text[8]; };
typedef int (*Callback)(struct Pair *);
volatile const enum Choice choice = Second;
union Payload payload = { 7 };
struct Pair pairs[2];
int helper(struct Pair *p) { return p->count; }
Callback callback = helper;
int ab(void) { return 1; }
int bA(void) { return 2; }
__attribute__((noinline)) int consume(int x) { __asm__ volatile("" : "+r"(x)); return x + 1; }
static inline int adjust(int x) { int a = consume(x); if (__builtin_expect(x == 7, 0)) a += consume(a + 1); return a; }
int optHelper(int x) { int result = adjust(x); if (x & 1) result += consume(x + 5); else result -= consume(x - 3); return consume(result) + x; }
int main(void) { return helper(&value) + optHelper(7); }
C
# Retain the object until dsymutil has read it.
export MEH_CACHE_DIR="$tmp/cache"
MEH_BACKEND= "$compiler" build "$root/tools/mld/main.meh" --stdlib "$root/stdlib" --static-runtime --static-stdlib -o "$tmp/mld"
sdk=$(/usr/bin/xcrun --sdk macosx --show-sdk-path)
for optimisation in 0 2; do
 for version in 2 3 4 5; do
 /usr/bin/clang -target arm64-apple-macos15 -gdwarf-$version -O$optimisation -c "$tmp/main.c" -o "$tmp/main.o"
 for producer in apple mld; do
 tool=/usr/bin/ld; [ "$producer" != mld ] || tool="$tmp/mld"
 for kind in executable dylib; do
  set --; [ "$kind" != dylib ] || set -- -dylib -install_name @rpath/probe.dylib
  image="$tmp/$producer-$kind-$version-O$optimisation"
  "$tool" -arch arm64 -platform_version macos 15 15 -syslibroot "$sdk" -lSystem "$@" "$tmp/main.o" -o "$image"
  /usr/bin/dsymutil "$image" -o "$image.dSYM"
  /usr/bin/dwarfdump --verify "$image.dSYM" > "$image.verify"
 done
 done
done
done
cat > "$tmp/names.cpp" <<'CPP'
namespace Source {
struct Base { int first; };
struct Pair : Base { double second; };
template<class T> struct Box { T value; };
Box<Pair> object = {{{7},2.5}};
int Café = 3;
int Value(int x) { return x + object.value.first; }
int Value(double x) { return int(x) + object.value.first; }
}
int main() { return Source::Value(1) - 8; }
CPP
for version in 4 5; do
 /usr/bin/clang++ -std=c++17 -target arm64-apple-macos15 -gdwarf-$version -O0 -c "$tmp/names.cpp" -o "$tmp/names.o"
 for producer in apple mld; do
  tool=/usr/bin/ld; [ "$producer" != mld ] || tool="$tmp/mld"
  for kind in executable dylib; do
   set --; [ "$kind" != dylib ] || set -- -dylib -install_name @rpath/names.dylib
   image="$tmp/$producer-$kind-cpp-$version"
   "$tool" -arch arm64 -platform_version macos 15 15 -syslibroot "$sdk" -lSystem "$@" "$tmp/names.o" -o "$image"
   /usr/bin/dsymutil "$image" -o "$image.dSYM"
   /usr/bin/dwarfdump --verify "$image.dSYM" > "$image.verify"
  done
 done
done
cat > "$tmp/unit-a.c" <<'C'
extern int companion(int);
int main(void) { return companion(7) - 8; }
C
cat > "$tmp/unit-b.c" <<'C'
struct Item { int value; };
struct Item item = { 1 };
int companion(int x) { return x + item.value; }
C
for unit in a b; do
 /usr/bin/clang -target arm64-apple-macos15 -gdwarf-5 -O0 -c "$tmp/unit-$unit.c" -o "$tmp/unit-$unit.o"
done
for producer in apple mld; do
 tool=/usr/bin/ld; [ "$producer" != mld ] || tool="$tmp/mld"
 for kind in executable dylib; do
  set --; [ "$kind" != dylib ] || set -- -dylib -install_name @rpath/multi-unit.dylib
  image="$tmp/$producer-$kind-multi-unit-5"
  "$tool" -arch arm64 -platform_version macos 15 15 -syslibroot "$sdk" -lSystem "$@" "$tmp/unit-a.o" "$tmp/unit-b.o" -o "$image"
  /usr/bin/dsymutil "$image" -o "$image.dSYM"
  /usr/bin/dwarfdump --verify "$image.dSYM" > "$image.verify"
 done
done
mkdir -p "$tmp/native-source/source"
cat > "$tmp/native-source/main.meh" <<'MEH'
@inc ./source
fn main() int64 { ret source.Value() - 7 }
MEH
cat > "$tmp/native-source/source/value.meh" <<'MEH'
@mod source
fn Value() int64 { ret 7 }
MEH
MEH_BACKEND= "$compiler" build "$tmp/native-source/main.meh" --stdlib "$root/stdlib" --static-runtime --static-stdlib --debug-info --linker mld -o "$tmp/native-image"
/usr/bin/dwarfdump --verify "$tmp/native-image.dSYM" > "$tmp/native-image.verify"
"$tmp/native-image"
go build -o "$tmp/reference" "$root/tests/object/macho_dsym_reader/reference.go"
go build -o "$tmp/dwarf-reference" "$root/tests/object/dwarf_info/reference.go" "$root/tests/object/dwarf_info/lines.go" "$root/tests/object/dwarf_info/ranges.go"
ruby "$root/tests/object/macho_dsym_reader/malformed.rb" "$tmp/mld-executable-4-O0.dSYM/Contents/Resources/DWARF/mld-executable-4-O0" "$tmp"
ruby "$root/tests/object/dwarf_info/malformed.rb" "$tmp/mld-executable-4-O0.dSYM/Contents/Resources/DWARF/mld-executable-4-O0" "$tmp" 4
ruby "$root/tests/object/dwarf_info/malformed.rb" "$tmp/mld-executable-5-O0.dSYM/Contents/Resources/DWARF/mld-executable-5-O0" "$tmp" 5
ruby "$root/tests/object/dwarf_info/malformed_lists.rb" "$tmp/mld-executable-4-O2.dSYM/Contents/Resources/DWARF/mld-executable-4-O2" "$tmp" 4
ruby "$root/tests/object/dwarf_info/malformed_lists.rb" "$tmp/mld-executable-5-O2.dSYM/Contents/Resources/DWARF/mld-executable-5-O2" "$tmp" 5
printf 'meh leak report: 0 object(s) never freed (0 bytes total)\n' > "$tmp/expected-leaks"
for backend in '' llvm; do
 CC=/missing/dsym-check-cc CXX=/missing/dsym-check-cxx MEH_BACKEND="$backend" "$compiler" test "$tmp/unit-source/main.meh" --stdlib "$root/stdlib" --runtime full --static-runtime --static-stdlib --workers 1 --timeout 30
 CC=/missing/dsym-check-cc CXX=/missing/dsym-check-cxx MEH_BACKEND="$backend" "$compiler" build "$tmp/check-source/main.meh" --stdlib "$root/stdlib" --runtime full --static-runtime --static-stdlib -o "$tmp/check"
 MEH_BACKEND="$backend" "$compiler" build "$root/tools/mob/main.meh" --stdlib "$root/stdlib" --static-runtime --static-stdlib -o "$tmp/mob"
 for image in "$tmp"/*.dSYM/Contents/Resources/DWARF/*; do
  "$tmp/reference" "$image" > "$tmp/expected"
  MEH_LEAK=1 "$tmp/check" "$image" > "$tmp/actual" 2> "$tmp/leaks"
  cmp "$tmp/expected-leaks" "$tmp/leaks"
  cmp "$tmp/expected" "$tmp/actual"
  "$tmp/mob" "$image" > "$tmp/inspection"
  "$tmp/dwarf-reference" "$image" > "$tmp/dwarf-expected"
  ruby "$root/tests/object/dwarf_info/compare.rb" "$tmp/dwarf-expected" "$tmp/inspection"
  "$tmp/dwarf-reference" "$image" lines > "$tmp/line-expected"
  /usr/bin/dwarfdump --debug-line "$image" > "$tmp/line-llvm"
  "$tmp/check" --lines "$image" > "$tmp/line-actual"
  ruby "$root/tests/object/dwarf_info/compare_lines.rb" "$tmp/line-expected" "$tmp/line-actual" "$tmp/line-llvm" api
  ruby "$root/tests/object/dwarf_info/compare_lines.rb" "$tmp/line-expected" "$tmp/inspection" "$tmp/line-llvm"
  "$tmp/dwarf-reference" "$image" lists > "$tmp/range-expected"
  /usr/bin/dwarfdump --verbose --debug-info "$image" > "$tmp/list-llvm"
  "$tmp/check" --lists "$image" > "$tmp/list-actual"
  ruby "$root/tests/object/dwarf_info/compare_lists.rb" "$tmp/range-expected" "$tmp/list-llvm" "$tmp/list-actual" api
  ruby "$root/tests/object/dwarf_info/compare_lists.rb" "$tmp/range-expected" "$tmp/list-llvm" "$tmp/inspection"
  /usr/bin/dwarfdump --debug-aranges "$image" > "$tmp/aranges.reference"
  "$tmp/check" --aranges "$image" > "$tmp/aranges.actual"
  ruby "$root/tests/object/dwarf_info/compare_aranges.rb" "$tmp/aranges.reference" "$tmp/aranges.actual" api
  ruby "$root/tests/object/dwarf_info/compare_aranges.rb" "$tmp/aranges.reference" "$tmp/inspection"
  /usr/bin/dwarfdump --apple-names --apple-types --apple-namespaces --apple-objc "$image" > "$tmp/apple.reference"
  "$tmp/check" --apple "$image" > "$tmp/apple.actual"
  ruby "$root/tests/object/dwarf_info/compare_apple.rb" "$tmp/apple.reference" "$tmp/dwarf-expected" "$tmp/apple.actual" api
  ruby "$root/tests/object/dwarf_info/compare_apple.rb" "$tmp/apple.reference" "$tmp/dwarf-expected" "$tmp/inspection"
  /usr/bin/dwarfdump --debug-names "$image" > "$tmp/names.reference"
  "$tmp/check" --names "$image" > "$tmp/names.actual"
  ruby "$root/tests/object/dwarf_info/compare_names.rb" "$tmp/names.reference" "$tmp/dwarf-expected" "$tmp/names.actual" api
  ruby "$root/tests/object/dwarf_info/compare_names.rb" "$tmp/names.reference" "$tmp/dwarf-expected" "$tmp/inspection"
  case "$image" in *-multi-unit-5.dSYM/*) grep -q '^V .* 1 1$' "$tmp/names.actual" ;; esac
  case "$image" in *-O2.dSYM/*) grep -q '^G ' "$tmp/range-expected"; grep -q '^P ' "$tmp/list-actual" ;; esac
  grep -q '^Mach-O ARM64 type=10 ' "$tmp/inspection"
  grep -q '__TEXT,__text.*zero-fill=false.*file-backed=false' "$tmp/inspection"
  grep -q '__DWARF,__debug_info.*file-backed=true' "$tmp/inspection"
  if grep -q '^compact-unwind:' "$tmp/inspection"; then echo 'decoded absent compact unwind bytes' >&2; exit 1; fi
  if grep -q '__TEXT,__eh_frame.*file-backed=true' "$tmp/inspection"; then
   grep -q '^dwarf-frames:' "$tmp/inspection"
   /usr/bin/dwarfdump --eh-frame "$image" > "$tmp/frames.reference"
   ruby "$root/tests/object/macho_image_reader/check_frames.rb" "$image" "$tmp/frames.reference" "$tmp/inspection"
  elif grep -q '^dwarf-frames:' "$tmp/inspection"; then echo 'decoded absent frame bytes' >&2; exit 1; fi
 done
 MEH_LEAK=1 "$tmp/check" "$tmp"/bad-*.image 2> "$tmp/leaks"
 cmp "$tmp/expected-leaks" "$tmp/leaks"
 MEH_LEAK=1 "$tmp/check" "$tmp"/invalid-dwarf-*.image 2> "$tmp/leaks"
 cmp "$tmp/expected-leaks" "$tmp/leaks"
 for damaged in "$tmp"/bad-*.image; do
  if "$tmp/mob" "$damaged" > "$tmp/rejected.out" 2> "$tmp/rejected.err"; then echo "accepted $damaged" >&2; exit 1; fi
  test ! -s "$tmp/rejected.out"
  test -s "$tmp/rejected.err"
 done
 for damaged in "$tmp"/invalid-dwarf-*.image; do
  if "$tmp/mob" "$damaged" > "$tmp/rejected.out" 2> "$tmp/rejected.err"; then echo "accepted $damaged" >&2; exit 1; fi
  test ! -s "$tmp/rejected.out"
  grep -q DWARF "$tmp/rejected.err"
 done
done
printf 'dSYM containers and DWARF 2–5: API/mob, independent Go sections/DIEs/attributes, executable/dylib companions and malformed inputs passed on both backends\n'

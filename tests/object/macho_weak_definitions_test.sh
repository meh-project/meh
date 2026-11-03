#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: macho_weak_definitions_test.sh COMPILER}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
[ "$(uname -s):$(uname -m)" = Darwin:arm64 ] || exit 0
objdump=${MEH_LLVM_PREFIX:-/opt/homebrew/opt/llvm}/bin/llvm-objdump
[ -x "$objdump" ] || objdump=$(command -v llvm-objdump)
tmp=$(mktemp -d /tmp/meh-macho-weak-definitions.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Weak-definition artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
. "$root/tests/object/source_groups.sh"
source_macho_weak_definitions=$(object_test_source "$root/tests/object/macho_weak_definitions.meh" "$tmp/source-macho_weak_definitions")
expect_exit() {
	expected=$1; shift
	result=0; "$@" || result=$?
	if [ "$result" != "$expected" ]; then
		printf 'expected exit %s, got %s: %s\n' "$expected" "$result" "$*" >&2; exit 1
	fi
}
cat > "$tmp/weak.s" <<'EOF'
.section __TEXT,__text,regular,pure_instructions
.p2align 2
.globl _answer
.weak_definition _answer
_answer: mov w0, #42
 ret
.section __DATA,__data
.p2align 3
.globl _data
.weak_definition _data
_data: .quad 23
.subsections_via_symbols
EOF
cat > "$tmp/caller.s" <<'EOF'
.section __TEXT,__text,regular,pure_instructions
.p2align 2
.globl _call, _get, _direct, _get_data
_call: b _answer
_get:
 adrp x0, _answer@GOTPAGE
 ldr x0, [x0, _answer@GOTPAGEOFF]
 ret
_direct:
 adrp x0, _answer@PAGE
 add x0, x0, _answer@PAGEOFF
 ret
_get_data:
 adrp x0, _data@GOTPAGE
 ldr x0, [x0, _data@GOTPAGEOFF]
 ret
.section __DATA,__data
.p2align 3
.globl _pointer, _positive, _negative
_pointer: .quad _answer
_positive: .quad _data+2
_negative: .quad _data-4
.subsections_via_symbols
EOF
cat > "$tmp/program.s" <<'EOF'
.section __TEXT,__text,regular,pure_instructions
.p2align 2
.globl _start
_start:
 bl _call
 mov x16, #1
 svc #0x80
.subsections_via_symbols
EOF
cat "$tmp/weak.s" "$tmp/caller.s" > "$tmp/combined.s"
sed -e 's/#42/#71/' -e 's/\.quad 23/.quad 73/' "$tmp/weak.s" > "$tmp/alternative-weak.s"
sed -e '/^\.weak_definition /d' -e 's/#42/#91/' -e 's/\.quad 23/.quad 93/' "$tmp/weak.s" > "$tmp/alternative-strong.s"
for name in weak caller combined program alternative-weak alternative-strong; do
	/usr/bin/clang -target arm64-apple-macos15 -c "$tmp/$name.s" -o "$tmp/$name.o"
done
/usr/bin/clang -dynamiclib "$tmp/weak.o" -Wl,-install_name,@rpath/libbaseweak.dylib -o "$tmp/libbaseweak.dylib"
/usr/bin/clang -dynamiclib "$tmp/alternative-weak.o" -o "$tmp/alternative-weak.dylib"
/usr/bin/clang -dynamiclib "$tmp/alternative-strong.o" -o "$tmp/alternative-unmarked.dylib"
/usr/bin/clang -dynamiclib "$tmp/alternative-strong.o" "$tmp/libbaseweak.dylib" -Wl,-rpath,@loader_path -o "$tmp/alternative-strong.dylib"
for arrangement in combined separate; do
	for mode in full live; do
		for kind in dylib exe; do
			set -- "$tmp/combined.o"
			if [ "$arrangement" = separate ]; then set -- "$tmp/weak.o" "$tmp/caller.o"; fi
			if [ "$mode" = live ]; then set -- "$@" -Wl,-dead_strip; fi
			if [ "$kind" = exe ]; then set -- "$@" "$tmp/program.o" -Wl,-e,_start
			else set -- "$@" -dynamiclib; fi
			/usr/bin/clang -target arm64-apple-macos15 "$@" -Wl,-no_fixup_chains -o "$tmp/$arrangement.$mode.apple.$kind"
		done
	done
done
cat > "$tmp/probe.c" <<'EOF'
#include <dlfcn.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
typedef int (*function)(void);
int main(int argc, char **argv) {
  if (argc != 5) return 1;
  if (argv[2][0] != '-' && !dlopen(argv[2], RTLD_NOW | RTLD_GLOBAL)) { fprintf(stderr, "%s\n", dlerror()); return 2; }
  void *image = dlopen(argv[1], RTLD_NOW | RTLD_LOCAL);
  if (!image) { fprintf(stderr, "%s\n", dlerror()); return 3; }
  function call = dlsym(image, "call");
  function (*get)(void) = dlsym(image, "get"), (*direct)(void) = dlsym(image, "direct");
  uintptr_t *(*get_data)(void) = dlsym(image, "get_data");
  function *pointer = dlsym(image, "pointer");
  uintptr_t *positive = dlsym(image, "positive"), *negative = dlsym(image, "negative");
  if (!call || !get || !direct || !get_data || !pointer || !positive || !negative) return 4;
  function canonical = get(); uintptr_t *data = get_data();
  if (!canonical || !data || call() != atoi(argv[3]) || canonical() != atoi(argv[3]) ||
      *pointer != canonical || *data != (uintptr_t)atoi(argv[4]) ||
      *positive != (uintptr_t)data + 2 || *negative != (uintptr_t)data - 4 || direct()() != 42) return 5;
  return 0;
}
EOF
/usr/bin/clang -Wall -Wextra -Werror "$tmp/probe.c" -o "$tmp/probe"
export MEH_CACHE_DIR="$tmp/cache" MEH_WEAK_DEFINITION_DIR="$tmp"
for backend in '' llvm; do
	MEH_BACKEND="$backend" "$compiler" build "$source_macho_weak_definitions" --stdlib "$root/stdlib" --static-runtime --static-stdlib --strip never --force -o "$tmp/generator"
	"$tmp/generator"
	for arrangement in combined separate; do
		for mode in full live; do
			for kind in dylib exe; do
				for control in apple meh command; do
					image="$tmp/$arrangement.$mode.$control.$kind"
					xcrun dyld_info -validate_only "$image" > "$tmp/validation" 2>&1 || { cat "$tmp/validation" >&2; exit 1; }
					inspection="$image"
					if [ "$control" = apple ]; then
						inspection="$tmp/apple.inspect"
						ruby "$root/tests/object/macho_weak_inspection.rb" "$image" "$inspection"
					fi
					"$objdump" --macho --weak-bind "$inspection" > "$tmp/table"
					awk '$1 ~ /^__/ { print $5, $6 }' "$tmp/table" | LC_ALL=C sort > "$tmp/$control.weak"
					/usr/bin/codesign -s - -f "$image"
					if [ "$kind" = dylib ]; then
						"$tmp/probe" "$image" - 42 23
						"$tmp/probe" "$image" "$tmp/alternative-weak.dylib" 71 73
						"$tmp/probe" "$image" "$tmp/alternative-strong.dylib" 91 93
					else
						chmod +x "$image"
						expect_exit 42 "$image"
						expect_exit 71 env DYLD_INSERT_LIBRARIES="$tmp/alternative-weak.dylib" "$image"
						expect_exit 42 env DYLD_INSERT_LIBRARIES="$tmp/alternative-unmarked.dylib" "$image"
						expect_exit 91 env DYLD_INSERT_LIBRARIES="$tmp/alternative-strong.dylib" "$image"
					fi
					printf 'object weak: %s %s %s %s passed\n' "$arrangement" "$mode" "$kind" "$control"
				done
				count=5; if [ "$kind:$mode" = exe:live ]; then count=1; fi
				[ "$(wc -l < "$tmp/apple.weak" | tr -d ' ')" = "$count" ]
				diff -u "$tmp/apple.weak" "$tmp/meh.weak"
				diff -u "$tmp/apple.weak" "$tmp/command.weak"
			done
		done
	done
done

#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: macho_weak_imports_test.sh COMPILER}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
[ "$(uname -s):$(uname -m)" = Darwin:arm64 ] || exit 0
objdump=${MEH_LLVM_PREFIX:-/opt/homebrew/opt/llvm}/bin/llvm-objdump
[ -x "$objdump" ] || objdump=$(command -v llvm-objdump)
tmp=$(mktemp -d /tmp/meh-macho-weak-imports.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Weak-import artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
. "$root/tests/object/source_groups.sh"
source_macho_weak_imports=$(object_test_source "$root/tests/object/macho_weak_imports.meh" "$tmp/source-macho_weak_imports")
cat > "$tmp/provider.s" <<'EOF'
.section __TEXT,__text,regular,pure_instructions
.p2align 2
.globl _dynamic_weak_fn, _dynamic_weak_unused
.weak_definition _dynamic_weak_fn, _dynamic_weak_unused
_dynamic_weak_fn: mov w0, #17
 ret
_dynamic_weak_unused: mov w0, #3
 ret
.section __DATA,__data
.p2align 3
.globl _dynamic_weak_data
.weak_definition _dynamic_weak_data
_dynamic_weak_data: .quad 23
.subsections_via_symbols
EOF
sed -e 's/#17/#71/' -e 's/\.quad 23/.quad 73/' "$tmp/provider.s" > "$tmp/alternative-weak.s"
sed -e '/^\.weak_definition /d' -e 's/#17/#91/' -e 's/\.quad 23/.quad 93/' "$tmp/provider.s" > "$tmp/alternative-strong.s"
cat > "$tmp/consumer.s" <<'EOF'
.section __TEXT,__text,regular,pure_instructions
.p2align 2
.globl _call_value, _address_value
_call_value: b _dynamic_weak_fn
_address_value:
 adrp x0, _dynamic_weak_data@GOTPAGE
 ldr x0, [x0, _dynamic_weak_data@GOTPAGEOFF]
 ret
_unused_call: b _dynamic_weak_unused
.section __DATA,__data
.p2align 3
.globl _positive, _plain, _negative, _function_pointer
_positive: .quad _dynamic_weak_data+2
_plain: .quad _dynamic_weak_data
_negative: .quad _dynamic_weak_data-4
_function_pointer: .quad _dynamic_weak_fn
.subsections_via_symbols
EOF
for name in provider alternative-weak alternative-strong consumer; do
	/usr/bin/clang -target arm64-apple-macos15 -c "$tmp/$name.s" -o "$tmp/$name.o"
done
/usr/bin/clang -dynamiclib "$tmp/provider.o" -Wl,-install_name,@rpath/libweak-provider.dylib -Wl,-no_fixup_chains -o "$tmp/libweak-provider.dylib"
/usr/bin/clang -dynamiclib "$tmp/alternative-weak.o" -o "$tmp/alternative-weak.dylib"
/usr/bin/clang -dynamiclib "$tmp/alternative-strong.o" "$tmp/libweak-provider.dylib" -Wl,-rpath,@loader_path -o "$tmp/alternative-strong.dylib"
for mode in full live; do
	set --; if [ "$mode" = live ]; then set -- -Wl,-dead_strip; fi
	/usr/bin/clang -dynamiclib "$tmp/consumer.o" "$tmp/libweak-provider.dylib" -Wl,-rpath,@loader_path -Wl,-no_fixup_chains "$@" -o "$tmp/$mode.apple.dylib"
done
cat > "$tmp/probe.c" <<'EOF'
#include <dlfcn.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
int main(int argc, char **argv) {
  if (argc != 5) return 1;
  if (argv[2][0] != '-' && !dlopen(argv[2], RTLD_NOW | RTLD_GLOBAL)) {
    fprintf(stderr, "%s\n", dlerror()); return 2;
  }
  void *image = dlopen(argv[1], RTLD_NOW | RTLD_LOCAL);
  if (!image) { fprintf(stderr, "%s\n", dlerror()); return 3; }
  int (*call_value)(void) = dlsym(image, "call_value");
  uintptr_t *(*address_value)(void) = dlsym(image, "address_value");
  uintptr_t *plain = dlsym(image, "plain"), *positive = dlsym(image, "positive"), *negative = dlsym(image, "negative");
  int (**function_pointer)(void) = dlsym(image, "function_pointer");
  if (!call_value || !address_value || !plain || !positive || !negative || !function_pointer) return 4;
  uintptr_t *data = address_value();
  if (!data || *data != (uintptr_t)atoi(argv[4]) || call_value() != atoi(argv[3]) ||
      !*function_pointer || (*function_pointer)() != atoi(argv[3]) || *plain != (uintptr_t)data ||
      *positive != (uintptr_t)data + 2 || *negative != (uintptr_t)data - 4) return 5;
  return 0;
}
EOF
/usr/bin/clang -Wall -Wextra -Werror "$tmp/probe.c" -o "$tmp/probe"
export MEH_CACHE_DIR="$tmp/cache" MEH_WEAK_IMPORT_DIR="$tmp"
for backend in '' llvm; do
	MEH_BACKEND="$backend" "$compiler" build "$source_macho_weak_imports" --stdlib "$root/stdlib" --static-runtime --static-stdlib --strip never --force -o "$tmp/generator"
	"$tmp/generator"
	for mode in full live; do
		for control in apple meh command; do
			image="$tmp/$mode.$control.dylib"
			xcrun dyld_info -validate_only "$image" > "$tmp/validation.log" 2>&1 || { cat "$tmp/validation.log" >&2; exit 1; }
			inspection="$image"
			if [ "$control" = apple ]; then
				# Apple ld currently writes -4 as a ten-byte unsigned value in
				# this weak stream, which LLVM's signed decoder rejects. For
				# inspection only, sign-extend that exact encoding in a copy.
				# Runtime probes below always load the unmodified Apple image;
				# Meh's signed stream is decoded without any alteration.
				inspection="$tmp/apple.inspect.dylib"
				ruby "$root/tests/object/macho_weak_inspection.rb" "$image" "$inspection"
			fi
			"$objdump" --macho --weak-bind "$inspection" > "$tmp/weak.table"
			awk '$1 ~ /^__/ { print $5, $6 }' "$tmp/weak.table" | LC_ALL=C sort > "$tmp/$control.weak"
			/usr/bin/codesign -s - -f "$image"
			"$tmp/probe" "$image" - 17 23 || { echo "$mode $control default binding failed" >&2; exit 1; }
			"$tmp/probe" "$image" "$tmp/alternative-weak.dylib" 71 73 || { echo "$mode $control weak coalescing failed" >&2; exit 1; }
			"$tmp/probe" "$image" "$tmp/alternative-strong.dylib" 91 93 || { echo "$mode $control strong override failed" >&2; exit 1; }
		done
		count=7; if [ "$mode" = live ]; then count=6; fi
		[ "$(wc -l < "$tmp/apple.weak" | tr -d ' ')" = "$count" ] || { echo 'unexpected Apple weak fixup count' >&2; cat "$tmp/apple.weak" >&2; exit 1; }
		diff -u "$tmp/apple.weak" "$tmp/meh.weak"
		diff -u "$tmp/apple.weak" "$tmp/command.weak"
	done
done
printf 'Mach-O imported weak definitions: calls, GOT, signed pointers, dead stripping and coalescing passed on both backends\n'

#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: macho_image_test.sh COMPILER}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
[ "$(uname -s):$(uname -m)" = Darwin:arm64 ] || exit 0
tmp=$(mktemp -d /tmp/meh-macho-image.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Mach-O image artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
. "$root/tests/object/source_groups.sh"
source_macho_image=$(object_test_source "$root/tests/object/macho_image.meh" "$tmp/source-macho_image")
cat > "$tmp/executable.s" <<'EOF'
.section __TEXT,__text,regular,pure_instructions
.p2align 2
.globl _start
_start:
 b _exit
EOF
cat > "$tmp/executable.helper.s" <<'EOF'
.section __TEXT,__text,regular,pure_instructions
.p2align 2
.globl _exit
_exit:
 mov x0, #23
 mov x16, #1
 svc #0x80
EOF
cat > "$tmp/dylib.s" <<'EOF'
.section __TEXT,__text,regular,pure_instructions
.p2align 2
.globl _answer
_answer:
 b _helper
.section __DATA,__data
.p2align 3
.globl _pointer, _imported
_pointer: .quad _helper
_imported: .quad _getpid
EOF
cat > "$tmp/dylib.helper.s" <<'EOF'
.section __TEXT,__text,regular,pure_instructions
.p2align 2
.globl _helper
_helper:
 mov w0, #42
 ret
EOF
for name in executable dylib executable.helper dylib.helper; do /usr/bin/clang -target arm64-apple-macos11 -c "$tmp/$name.s" -o "$tmp/$name.o"; done
cat > "$tmp/probe.c" <<'EOF'
#include <dlfcn.h>
#include <stdio.h>
int main(int argc, char **argv) {
  if (argc != 2) return 1;
  void *handle = dlopen(argv[1], RTLD_NOW | RTLD_LOCAL);
  if (!handle) { fprintf(stderr, "%s\n", dlerror()); return 2; }
  int (*answer)(void) = (int (*)(void))dlsym(handle, "answer");
  int (*helper)(void) = (int (*)(void))dlsym(handle, "helper");
  void **pointer = (void **)dlsym(handle, "pointer");
  void **imported = (void **)dlsym(handle, "imported");
  void *getpid_symbol = dlsym(RTLD_DEFAULT, "getpid");
  if (!answer || !helper || !pointer || !imported || !getpid_symbol || answer() != 42 ||
      *pointer != (void *)helper || *imported != getpid_symbol) return 3;
  return dlclose(handle) != 0;
}
EOF
/usr/bin/clang "$tmp/probe.c" -o "$tmp/probe"
export MEH_CACHE_DIR="$tmp/cache" MEH_MACHO_IMAGE_DIR="$tmp"
for backend in '' llvm; do
	MEH_BACKEND="$backend" "$compiler" build "$source_macho_image" --stdlib "$root/stdlib" --static-runtime --static-stdlib --strip never --force -o "$tmp/generator"
	"$tmp/generator"
	for name in executable dylib dylib.weak; do
		if ! xcrun dyld_info -validate_only "$tmp/$name.image" > "$tmp/$name.validation" 2>&1 || [ "$(wc -l < "$tmp/$name.validation")" -ne 1 ]; then cat "$tmp/$name.validation" >&2; exit 1; fi
		/usr/bin/codesign -s - -f "$tmp/$name.image"
	done
	chmod +x "$tmp/executable.image"
	status=0; "$tmp/executable.image" || status=$?
	[ "$status" = 23 ] || { echo "generated executable returned $status" >&2; exit 1; }
	"$tmp/probe" "$tmp/dylib.image" || { echo 'generated dylib failed to load or execute' >&2; exit 1; }
	"$tmp/probe" "$tmp/dylib.weak.image" || { echo 'generated weak dylib failed to load or execute' >&2; exit 1; }
done

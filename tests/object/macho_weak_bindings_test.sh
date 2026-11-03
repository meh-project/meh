#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
compiler=${1:?usage: macho_weak_bindings_test.sh COMPILER}
case "$compiler" in /*) ;; *) compiler="$PWD/$compiler" ;; esac
[ "$(uname -s):$(uname -m)" = Darwin:arm64 ] || exit 0
objdump=${MEH_LLVM_PREFIX:-/opt/homebrew/opt/llvm}/bin/llvm-objdump
[ -x "$objdump" ] || objdump=$(command -v llvm-objdump)
tmp=$(mktemp -d /tmp/meh-macho-weak-bindings.XXXXXX)
cleanup() { status=$?; if [ "$status" = 0 ]; then rm -rf "$tmp"; else printf 'Weak-binding artefacts: %s\n' "$tmp" >&2; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
. "$root/tests/object/source_groups.sh"
source_macho_weak_bindings=$(object_test_source "$root/tests/object/macho_weak_bindings.meh" "$tmp/source-macho_weak_bindings")
cat > "$tmp/provider.s" <<'EOF'
.section __DATA,__data
.p2align 3
.globl _weak_value, _provider_pointer
.weak_definition _weak_value
_weak_value: .quad 77
_provider_pointer: .quad _weak_value
.subsections_via_symbols
EOF
cat > "$tmp/weak.s" <<'EOF'
.section __DATA,__data
.p2align 3
.globl _weak_pointer, _weak_plain, _weak_value
.weak_definition _weak_value
_weak_pointer: .quad _weak_value+2
_weak_plain: .quad _weak_value
_weak_value: .quad 23
.subsections_via_symbols
EOF
sed '/^\.weak_definition /d' "$tmp/weak.s" > "$tmp/strong.s"
for name in provider weak strong; do
	/usr/bin/clang -target arm64-apple-macos15 -c "$tmp/$name.s" -o "$tmp/$name.o"
done
/usr/bin/clang -dynamiclib "$tmp/provider.o" -Wl,-no_fixup_chains -o "$tmp/provider.dylib"
/usr/bin/clang -dynamiclib "$tmp/weak.o" -Wl,-no_fixup_chains -Wl,-no_adhoc_codesign -o "$tmp/weak.original.dylib"
/usr/bin/clang -dynamiclib "$tmp/strong.o" "$tmp/provider.dylib" -Wl,-no_fixup_chains -Wl,-no_adhoc_codesign -o "$tmp/strong.original.dylib"
cat > "$tmp/probe.c" <<'EOF'
#include <dlfcn.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
int main(int argc, char **argv) {
  if (argc != 4) return 1;
  int strong_first = strcmp(argv[3], "strong") == 0;
  if (strong_first && !dlopen(argv[2], RTLD_NOW | RTLD_GLOBAL)) return 7;
  void *provider = dlopen(argv[1], RTLD_NOW | RTLD_GLOBAL);
  if (!provider) { fprintf(stderr, "%s\n", dlerror()); return 2; }
  uintptr_t *initial = dlsym(provider, "weak_value");
  uintptr_t **provider_pointer = dlsym(provider, "provider_pointer");
  if (!initial || *initial != 77 || !provider_pointer || (!strong_first && *provider_pointer != initial)) return 3;
  void *image = dlopen(argv[2], RTLD_NOW | RTLD_GLOBAL);
  if (!image) { fprintf(stderr, "%s\n", dlerror()); return 4; }
  uintptr_t *value = dlsym(image, "weak_value");
  uintptr_t *pointer = dlsym(image, "weak_pointer"), *plain = dlsym(image, "weak_plain");
  if (!value || !pointer || !plain) return 5;
  int is_weak = strcmp(argv[3], "weak") == 0;
  uintptr_t *expected = is_weak ? initial : value;
  if (*plain != (uintptr_t)expected || *pointer != (uintptr_t)expected + 2 ||
      *provider_pointer != (strong_first ? value : initial) || *expected != (is_weak ? 77 : 23)) return 6;
  return 0;
}
EOF
/usr/bin/clang -Wall -Wextra -Werror "$tmp/probe.c" -o "$tmp/probe"
export MEH_CACHE_DIR="$tmp/cache" MEH_WEAK_BIND_DIR="$tmp"
for backend in '' llvm; do
	MEH_BACKEND="$backend" "$compiler" test "$source_macho_weak_bindings" --stdlib "$root/stdlib" --static-runtime --static-stdlib --workers 1 --timeout 60
	# Replace only the weak stream in each unsigned Apple image. Ordinary
	# rebases remain: coalescing runs after the initial slide adjustment.
	ruby - "$tmp" <<'RUBY'
dir = ARGV.fetch(0)
%w[weak strong].each do |name|
  bytes = File.binread("#{dir}/#{name}.original.dylib")
  info = linkedit = nil
  at = 32
  bytes.unpack1('@16V').times do
    cmd, size = bytes.byteslice(at, 8).unpack('V2')
    raise 'unexpected signature' if cmd == 0x1d
    info = at if cmd == 0x80000022
    linkedit = at if cmd == 0x19 && bytes.byteslice(at + 8, 16).split("\0", 2).first == '__LINKEDIT'
    at += size
  end
  raise 'missing weak-binding command' unless info && linkedit && bytes.unpack1("@#{info + 28}V") > 0
  stream = File.binread("#{dir}/#{name}.bin")
  bytes << "\0" * ((8 - bytes.bytesize % 8) % 8)
  offset = bytes.bytesize
  bytes << stream
  bytes[info + 24, 8] = [offset, stream.bytesize].pack('V2')
  file_size = bytes.bytesize - bytes.unpack1("@#{linkedit + 40}Q<")
  bytes[linkedit + 32, 8] = [((file_size + 16383) & ~16383)].pack('Q<')
  bytes[linkedit + 48, 8] = [file_size].pack('Q<')
  File.binwrite("#{dir}/#{name}.patched.dylib", bytes)
end
RUBY
	for name in weak strong; do
		for image in original patched; do
			xcrun dyld_info -validate_only "$tmp/$name.$image.dylib" > "$tmp/validation.log" 2>&1 || { cat "$tmp/validation.log" >&2; exit 1; }
			"$objdump" --macho --weak-bind --rebase "$tmp/$name.$image.dylib" | sed '1d' > "$tmp/$image.table"
			/usr/bin/codesign -s - -f "$tmp/$name.$image.dylib"
			"$tmp/probe" "$tmp/provider.dylib" "$tmp/$name.$image.dylib" "$name" || { echo "$name $image coalescing failed" >&2; exit 1; }
			if [ "$name" = strong ]; then
				"$tmp/probe" "$tmp/provider.dylib" "$tmp/$name.$image.dylib" late || { echo "$name $image late-load control failed" >&2; exit 1; }
			fi
		done
		diff -u "$tmp/original.table" "$tmp/patched.table"
		# Signing changes the load commands, so restore the unsigned control
		# before the next backend patches it.
		/usr/bin/codesign --remove-signature "$tmp/$name.original.dylib"
	done
done
printf 'Mach-O weak streams: Apple tables, dyld coalescing and strong overrides passed on both backends\n'
